String buildKakaoMapHtml({
  required String kakaoApiKey,
  required double lat,
  required double lng,
}) {
  return '''
<!DOCTYPE html>
<html>
  <head>
    <meta charset="UTF-8" />
    <meta name="viewport" content="width=device-width, initial-scale=1.0" />
    <script id="kakao-sdk" type="text/javascript" src="https://dapi.kakao.com/v2/maps/sdk.js?autoload=false&appkey=$kakaoApiKey&libraries=services,clusterer,drawing"></script>
    <style>
      html, body, #map { margin: 0; padding: 0; width: 100%; height: 100%; }
    </style>
  </head>
  <body>
    <div id="map"></div>
    <script>
      let map = null;
      let locationOverlay = null;
      let destinationOverlay = null;
      let mapInitRequested = false;
      window.__mapReady = false;
      const initialLat = $lat;
      const initialLng = $lng;

      function createLatLng(lat, lng) {
        if (!window.kakao || !kakao.maps || !kakao.maps.LatLng) {
          return null;
        }
        return new kakao.maps.LatLng(lat, lng);
      }

      function resolveNearbyPlace(lat, lng) {
        try {
          if (!window.kakao || !kakao.maps || !kakao.maps.services) {
            return;
          }

          const sendNearbyPayload = function(payload) {
            if (typeof NearbyPlace !== 'undefined') {
              NearbyPlace.postMessage(JSON.stringify(payload));
            }
          };

          const resolvePoiName = function(query, callback) {
            try {
              if (!query || !query.trim()) {
                callback('');
                return;
              }

              const places = new kakao.maps.services.Places();
              const center = new kakao.maps.LatLng(lat, lng);

              places.keywordSearch(
                query,
                function(data, status) {
                  try {
                    if (status !== kakao.maps.services.Status.OK || !data || data.length === 0) {
                      callback('');
                      return;
                    }

                    const nearest = data.find(function(item) {
                      if (!item || !item.place_name) {
                        return false;
                      }
                      const distance = Number(item.distance || 99999);
                      return Number.isFinite(distance) && distance <= 120;
                    });

                    callback(nearest && nearest.place_name ? nearest.place_name : '');
                  } catch (_) {
                    callback('');
                  }
                },
                {
                  location: center,
                  radius: 120,
                  size: 5,
                  sort: kakao.maps.services.SortBy.DISTANCE,
                },
              );
            } catch (_) {
              callback('');
            }
          };

          const geocoder = new kakao.maps.services.Geocoder();
          geocoder.coord2Address(lng, lat, function(result, status) {
            try {
              if (status !== kakao.maps.services.Status.OK || !result || result.length === 0) {
                return;
              }

              const road = result[0].road_address || null;
              const lot = result[0].address || null;
              const roadAddress = road && road.address_name ? road.address_name : '';
              const lotAddress = lot && lot.address_name ? lot.address_name : '';
              const addressQuery = roadAddress || lotAddress;

              resolvePoiName(addressQuery, function(poiName) {
                const payload = {
                  poiName: poiName || '',
                  buildingName: road && road.building_name ? road.building_name : '',
                  roadAddress: roadAddress,
                  lotAddress: lotAddress,
                };
                sendNearbyPayload(payload);
              });
            } catch (e) {
              if (typeof MapError !== 'undefined') {
                MapError.postMessage(String(e));
              }
            }
          });
        } catch (e) {
          if (typeof MapError !== 'undefined') {
            MapError.postMessage(String(e));
          }
        }
      }

      window.__searchPlace = function(keyword, target) {
        try {
          if (!window.kakao || !kakao.maps || !kakao.maps.services) {
            return;
          }

          const query = (keyword || '').trim();
          if (!query) {
            return;
          }

          const queryNorm = query.replace(/\\s+/g, '').toLowerCase();
          const isStationQuery = queryNorm.endsWith('역');

          const places = new kakao.maps.services.Places();

          places.keywordSearch(
            query,
            function(data, status) {
              try {
                if (status !== kakao.maps.services.Status.OK || !data || data.length === 0) {
                  if (typeof PlaceSearchResult !== 'undefined') {
                    PlaceSearchResult.postMessage(JSON.stringify({ ok: false, target: target || 'destination' }));
                  }
                  return;
                }

                const normalized = function(value) {
                  return (value || '').replace(/\\s+/g, '').toLowerCase();
                };

                const scoreCandidate = function(item) {
                  const nameNorm = normalized(item.place_name);
                  const roadNorm = normalized(item.road_address_name);
                  const lotNorm = normalized(item.address_name);
                  const category = (item.category_name || '').toLowerCase();

                  let score = 0;

                  if (nameNorm === queryNorm) {
                    score += 10000;
                  }
                  if (nameNorm.includes(queryNorm)) {
                    score += 5000;
                  }
                  if (roadNorm.includes(queryNorm) || lotNorm.includes(queryNorm)) {
                    score += 1200;
                  }
                  if (item.category_group_code === 'SW8' || category.includes('지하철역')) {
                    score += 1800;
                  }
                  if (isStationQuery && nameNorm.includes(queryNorm) && nameNorm.includes('출구')) {
                    score += 2600;
                  }
                  return score;
                };

                const hasStrongNameMatch = data.some(function(item) {
                  const nameNorm = normalized(item.place_name);
                  return nameNorm.includes(queryNorm);
                });

                const pool = hasStrongNameMatch
                    ? data.filter(function(item) {
                        return normalized(item.place_name).includes(queryNorm);
                      })
                    : data;

                const ranked = pool
                    .slice()
                    .sort(function(a, b) {
                      return scoreCandidate(b) - scoreCandidate(a);
                    });

                const candidates = ranked.slice(0, 8).map(function(item) {
                  return {
                    placeName: item.place_name || '',
                    roadAddress: item.road_address_name || '',
                    lotAddress: item.address_name || '',
                    distance: item.distance || '',
                    lat: item.y || '',
                    lng: item.x || '',
                  };
                });

                if (typeof PlaceSearchResult !== 'undefined') {
                  PlaceSearchResult.postMessage(JSON.stringify({
                    ok: true,
                    target: target || 'destination',
                    candidates: candidates,
                  }));
                }
              } catch (e) {
                if (typeof MapError !== 'undefined') {
                  MapError.postMessage(String(e));
                }
              }
            },
            {
              size: 15,
            },
          );
        } catch (e) {
          if (typeof MapError !== 'undefined') {
            MapError.postMessage(String(e));
          }
        }
      };

      function createOrMoveMarker(lat, lng) {
        const position = createLatLng(lat, lng);
        if (!position || !map) {
          return;
        }

        if (!locationOverlay) {
          const dot = '<div style="width:14px;height:14px;border-radius:50%;background:#1A73E8;border:2px solid #FFFFFF;box-shadow:0 0 0 3px rgba(26,115,232,0.25);"></div>';
          locationOverlay = new kakao.maps.CustomOverlay({
            position: position,
            content: dot,
            xAnchor: 0.5,
            yAnchor: 0.5,
            zIndex: 3,
          });
          locationOverlay.setMap(map);
        } else {
          locationOverlay.setMap(map);
          locationOverlay.setPosition(position);
        }
      }

      function createOrMoveDestinationMarker(lat, lng) {
        const position = createLatLng(lat, lng);
        if (!position || !map) {
          return;
        }

        const pin = '<div style="display:flex;align-items:center;justify-content:center;width:22px;height:22px;border-radius:50% 50% 50% 0;background:#E53935;transform:rotate(-45deg);box-shadow:0 4px 12px rgba(229,57,53,0.28);"><div style="width:9px;height:9px;border-radius:50%;background:#FFFFFF;transform:rotate(45deg);"></div></div>';

        if (!destinationOverlay) {
          destinationOverlay = new kakao.maps.CustomOverlay({
            position: position,
            content: pin,
            xAnchor: 0.32,
            yAnchor: 1,
            zIndex: 4,
          });
          destinationOverlay.setMap(map);
        } else {
          destinationOverlay.setMap(map);
          destinationOverlay.setPosition(position);
        }
      }

      function initMap() {
        try {
          const center = createLatLng(initialLat, initialLng);
          if (!center) {
            return;
          }
          map = new kakao.maps.Map(document.getElementById('map'), {
            center: center,
            level: 4,
          });
          createOrMoveMarker(initialLat, initialLng);
          resolveNearbyPlace(initialLat, initialLng);
          window.__mapReady = true;
          if (typeof MapReady !== 'undefined') {
            MapReady.postMessage('ok');
          }
        } catch (e) {
          if (typeof MapError !== 'undefined') {
            MapError.postMessage(String(e));
          }
        }
      }

      window.__moveTo = function(lat, lng) {
        try {
          if (!map) return;
          const position = createLatLng(lat, lng);
          if (!position) {
            return;
          }
          map.setCenter(position);
          createOrMoveMarker(lat, lng);
          resolveNearbyPlace(lat, lng);
        } catch (e) {
          if (typeof MapError !== 'undefined') {
            MapError.postMessage(String(e));
          }
        }
      };

      window.__showDestination = function(lat, lng) {
        try {
          if (!map) return;
          const position = createLatLng(lat, lng);
          if (!position) {
            return;
          }
          map.setCenter(position);
          createOrMoveDestinationMarker(lat, lng);
        } catch (e) {
          if (typeof MapError !== 'undefined') {
            MapError.postMessage(String(e));
          }
        }
      };

      window.__flutterInit = function() {
        if (mapInitRequested || window.__mapReady) {
          return;
        }
        mapInitRequested = true;

        let retryCount = 0;

        function tryInit() {
          try {
            if (window.__mapReady) {
              return;
            }

            if (typeof kakao === 'undefined' || !kakao.maps || !kakao.maps.load) {
              retryCount += 1;
              if (retryCount < 60) {
                setTimeout(tryInit, 120);
                return;
              }
              return;
            }

            kakao.maps.load(function() {
              if (!window.__mapReady) {
                initMap();
              }
            });

            if (!window.__mapReady) {
              retryCount += 1;
              if (retryCount < 60) {
                setTimeout(tryInit, 120);
              }
            }
          } catch (e) {
            if (typeof MapError !== 'undefined') {
              MapError.postMessage(String(e));
            }
          }
        }

        tryInit();
      };

      window.onload = function() {
        try {
          window.__flutterInit();
        } catch (e) {}
      };
    </script>
  </body>
</html>
''';
}
