String buildKakaoMapHtml({
  required String kakaoApiKey,
  required double lat,
  required double lng,
  bool showInitialUserMarker = true,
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

      @keyframes pulseBoarding {
        0% { transform: translate(-50%, -50%) scale(1); opacity: 0.8; }
        50% { transform: translate(-50%, -50%) scale(1.5); opacity: 0.3; }
        100% { transform: translate(-50%, -50%) scale(2); opacity: 0; }
      }
    </style>
  </head>
  <body>
    <div id="map"></div>
    <script>
      let map = null;
      let locationOverlay = null;
      // headingLayer: 회전하는 화살표/부채꼴 컨테이너, fovLayer/arrowLayer: 표시 on/off 대상.
      let locationHeadingLayer = null;
      let locationFovLayer = null;
      let locationArrowLayer = null;
      let startOverlay = null;
      let destinationOverlay = null;
      let routePolyline = null;
      let routePolylines = [];
      let routeArrows = [];
      let transitMarkers = [];
      let busMarkers = [];
      window.__lastSegments = []; // Store for zoom-based refresh
      let showMarkerLabels = false;
      let lastHeading = 0;
      let mapInitRequested = false;
      window.__mapReady = false;
      window.__fovVisible = false;
      const initialLat = $lat;
      const initialLng = $lng;

      function createLatLng(lat, lng) {
        if (!window.kakao || !kakao.maps || !kakao.maps.LatLng) {
          return null;
        }
        return new kakao.maps.LatLng(lat, lng);
      }

      function darkenHexColor(hex, amount) {
          try {
              let color = (hex || '#1F67D8').trim();
              if (color.startsWith('#')) color = color.slice(1);
              if (color.length === 3) color = color.split('').map(c => c + c).join('');
              
              const num = parseInt(color, 16);
              let r = (num >> 16) - amount;
              let g = ((num >> 8) & 0x00FF) - amount;
              let b = (num & 0x0000FF) - amount;
              
              r = Math.max(0, r);
              g = Math.max(0, g);
              b = Math.max(0, b);
              
              return "#" + ((1 << 24) | (r << 16) | (g << 8) | b).toString(16).slice(1);
          } catch (_) {
              return '#222222';
          }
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

      window.__searchPlace = function(keyword, target, userLat, userLng) {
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
          const options = { size: 15 };
          
          if (userLat && userLng) {
            options.location = new kakao.maps.LatLng(userLat, userLng);
            options.sort = kakao.maps.services.SortBy.ACCURACY; 
          }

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

                // 과도한 필터링 대신 카카오 SDK의 검색 결과를 최대한 활용
                const ranked = data
                    .slice()
                    .sort(function(a, b) {
                      return scoreCandidate(b) - scoreCandidate(a);
                    });

                const candidates = ranked.slice(0, 10).map(function(item) {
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
            options
          );
        } catch (e) {
          if (typeof MapError !== 'undefined') {
            MapError.postMessage(String(e));
          }
        }
      };

      function createLocationMarkerContent() {
        const marker = document.createElement('div');
        marker.style.position = 'relative';
        marker.style.width = '72px';
        marker.style.height = '72px';
        marker.style.pointerEvents = 'none';

        const headingLayer = document.createElement('div');
        headingLayer.style.position = 'absolute';
        headingLayer.style.left = '50%';
        headingLayer.style.top = '50%';
        headingLayer.style.width = '72px';
        headingLayer.style.height = '72px';
        headingLayer.style.transform = 'translate(-50%, -50%) rotate(' + lastHeading + 'deg)';
        headingLayer.style.transformOrigin = '50% 50%';

        const rippleA = document.createElement('div');
        rippleA.style.position = 'absolute';
        rippleA.style.left = '50%';
        rippleA.style.top = '50%';
        rippleA.style.width = '14px';
        rippleA.style.height = '14px';
        rippleA.style.borderRadius = '50%';
        rippleA.style.border = '2px solid rgba(26,115,232,0.45)';
        rippleA.style.transform = 'translate(-50%, -50%)';
        rippleA.style.animation = 'mapRipple 2200ms ease-out infinite';
        marker.appendChild(rippleA);

        const rippleB = document.createElement('div');
        rippleB.style.position = 'absolute';
        rippleB.style.left = '50%';
        rippleB.style.top = '50%';
        rippleB.style.width = '14px';
        rippleB.style.height = '14px';
        rippleB.style.borderRadius = '50%';
        rippleB.style.border = '2px solid rgba(26,115,232,0.34)';
        rippleB.style.transform = 'translate(-50%, -50%)';
        rippleB.style.animation = 'mapRipple 2200ms ease-out infinite';
        rippleB.style.animationDelay = '1100ms';
        marker.appendChild(rippleB);

        const fan = document.createElement('div');
        fan.style.id = 'fov-fan';
        fan.style.position = 'absolute';
        fan.style.left = '50%';
        fan.style.top = '50%';
        fan.style.width = '56px';
        fan.style.height = '56px';
        fan.style.borderRadius = '50%';
        fan.style.background = 'conic-gradient(from -32deg, rgba(26,115,232,0.42) 0deg, rgba(26,115,232,0.42) 64deg, rgba(26,115,232,0) 64deg, rgba(26,115,232,0) 360deg)';
        fan.style.transform = 'translate(-50%, -50%)';
        fan.style.opacity = window.__fovVisible ? '1' : '0';
        fan.style.transition = 'opacity 160ms ease, transform 180ms ease';
        headingLayer.appendChild(fan);

        const arrow = document.createElement('div');
        arrow.style.id = 'fov-arrow';
        arrow.style.position = 'absolute';
        arrow.style.left = '50%';
        arrow.style.top = '50%';
        arrow.style.width = '0';
        arrow.style.height = '0';
        arrow.style.borderLeft = '7px solid transparent';
        arrow.style.borderRight = '7px solid transparent';
        arrow.style.borderBottom = '20px solid #0A66E8';
        arrow.style.transform = 'translate(-50%, -116%)';
        arrow.style.filter = 'drop-shadow(0 2px 3px rgba(10,102,232,0.35))';
        arrow.style.opacity = window.__fovVisible ? '0' : '1';
        arrow.style.transition = 'opacity 160ms ease';
        headingLayer.appendChild(arrow);
        marker.appendChild(headingLayer);

        const dot = document.createElement('div');
        dot.style.position = 'absolute';
        dot.style.left = '50%';
        dot.style.top = '50%';
        dot.style.width = '14px';
        dot.style.height = '14px';
        dot.style.borderRadius = '50%';
        dot.style.background = '#1A73E8';
        dot.style.border = '2px solid #FFFFFF';
        dot.style.boxShadow = '0 0 0 3px rgba(26,115,232,0.25)';
        dot.style.transform = 'translate(-50%, -50%)';
        marker.appendChild(dot);

        return { marker, headingLayer, fan, arrow };
      }

      function createOrMoveMarker(lat, lng) {
        const position = createLatLng(lat, lng);
        if (!position || !map) {
          return;
        }

        if (!locationOverlay) {
          const { marker, headingLayer, fan, arrow } = createLocationMarkerContent();
          locationHeadingLayer = headingLayer;
          locationFovLayer = fan;
          locationArrowLayer = arrow;
          locationOverlay = new kakao.maps.CustomOverlay({
            position: position,
            content: marker,
            xAnchor: 0.5,
            yAnchor: 0.5,
            zIndex: 20, // Always on top
          });
          locationOverlay.setMap(map);
        } else {
          locationOverlay.setMap(map);
          locationOverlay.setPosition(position);
        }
      }

      window.__setHeading = function(heading) {
        try {
          if (!locationHeadingLayer) {
            return;
          }
          const value = Number(heading);
          if (!Number.isFinite(value)) {
            return;
          }
          // 지도는 회전하지 않고 마커 레이어만 회전시켜 시선 방향을 표시한다.
          const normalized = ((value % 360) + 360) % 360;
          lastHeading = normalized;
          locationHeadingLayer.style.transform = 'translate(-50%, -50%) rotate(' + normalized + 'deg)';
        } catch (e) {
          if (typeof MapError !== 'undefined') {
            MapError.postMessage(String(e));
          }
        }
      };

      window.__setFovVisible = function(visible) {
        try {
          if (!locationFovLayer || !locationArrowLayer) {
            return;
          }
          window.__fovVisible = !!visible;
          // 기본 상태: 화살표 ON / 부채꼴 OFF, 토글 상태: 화살표 OFF / 부채꼴 ON
          if (window.__fovVisible) {
            locationFovLayer.style.opacity = '1';
            locationFovLayer.style.transform = 'translate(-50%, -50%) scale(1)';
            locationArrowLayer.style.opacity = '0';
          } else {
            locationFovLayer.style.opacity = '0';
            locationFovLayer.style.transform = 'translate(-50%, -50%) scale(0.86)';
            locationArrowLayer.style.opacity = '1';
          }
        } catch (e) {
          if (typeof MapError !== 'undefined') {
            MapError.postMessage(String(e));
          }
        }
      };

      function createOrMoveStartMarker(lat, lng) {
        const position = createLatLng(lat, lng);
        if (!position || !map) {
          return;
        }

        const labelHtml = showMarkerLabels 
          ? '<div style="background:#22A06B;color:#FFFFFF;padding:4px 10px;border-radius:20px;font-size:12px;font-weight:bold;box-shadow:0 2px 6px rgba(0,0,0,0.2);white-space:nowrap;">출발</div>'
          : '<div style="display:flex;align-items:center;justify-content:center;width:22px;height:22px;border-radius:50% 50% 50% 0;background:#1A8754;transform:rotate(-45deg);box-shadow:0 4px 12px rgba(26,135,84,0.28);"><div style="width:9px;height:9px;border-radius:50%;background:#FFFFFF;transform:rotate(45deg);"></div></div>';

        if (!startOverlay) {
          startOverlay = new kakao.maps.CustomOverlay({
            position: position,
            content: labelHtml,
            xAnchor: 0.5,
            yAnchor: showMarkerLabels ? 1.5 : 1,
            zIndex: 10,
          });
          startOverlay.setMap(map);
        } else {
          startOverlay.setContent(labelHtml);
          startOverlay.setMap(map);
          startOverlay.setPosition(position);
        }
      }

      function createOrMoveDestinationMarker(lat, lng) {
        const position = createLatLng(lat, lng);
        if (!position || !map) {
          return;
        }

        const labelHtml = showMarkerLabels 
          ? '<div style="background:#E04F5F;color:#FFFFFF;padding:4px 10px;border-radius:20px;font-size:12px;font-weight:bold;box-shadow:0 2px 6px rgba(0,0,0,0.2);white-space:nowrap;">도착</div>'
          : '<div style="display:flex;align-items:center;justify-content:center;width:22px;height:22px;border-radius:50% 50% 50% 0;background:#E53935;transform:rotate(-45deg);box-shadow:0 4px 12px rgba(229,57,53,0.28);"><div style="width:9px;height:9px;border-radius:50%;background:#FFFFFF;transform:rotate(45deg);"></div></div>';

        if (!destinationOverlay) {
          destinationOverlay = new kakao.maps.CustomOverlay({
            position: position,
            content: labelHtml,
            xAnchor: 0.5,
            yAnchor: showMarkerLabels ? 1.5 : 1,
            zIndex: 10,
          });
          destinationOverlay.setMap(map);
        } else {
          destinationOverlay.setContent(labelHtml);
          destinationOverlay.setMap(map);
          destinationOverlay.setPosition(position);
        }
      }

      window.__setMarkerLabelsVisible = function(visible) {
        showMarkerLabels = !!visible;
        // 마커가 이미 있으면 갱신을 위해 재생성 유도하거나 스타일 수정 (단, 여기서는 마커 위치만 다시 찍는걸 추천)
        // 실제로는 다시 draw(setMap) 하도록 RouteDetailScreen 등에서 제어
      };

      function clearRouteLines() {
        try {
          if (routePolyline) {
            routePolyline.setMap(null);
            routePolyline = null;
          }
          if (Array.isArray(routePolylines)) {
            routePolylines.forEach(function(line) {
              if (line && typeof line.setMap === 'function') {
                line.setMap(null);
              }
            });
          }
          routePolylines = [];

          if (Array.isArray(routeArrows)) {
            routeArrows.forEach(function(arrow) {
              if (arrow && typeof arrow.setMap === 'function') {
                arrow.setMap(null);
              }
            });
          }
          routeArrows = [];

          if (Array.isArray(transitMarkers)) {
            transitMarkers.forEach(function(mk) {
              if (mk && typeof mk.setMap === 'function') {
                mk.setMap(null);
              }
            });
          }
          transitMarkers = [];

          if (Array.isArray(busMarkers)) {
            busMarkers.forEach(function(mk) {
              if (mk && typeof mk.setMap === 'function') {
                mk.setMap(null);
              }
            });
          }
          busMarkers = [];
        } catch (_) {
        }
      }

      function clearRouteMarkers() {
        if (startOverlay) {
          startOverlay.setMap(null);
          startOverlay = null;
        }
        if (destinationOverlay) {
          destinationOverlay.setMap(null);
          destinationOverlay = null;
        }
      }

      window.__drawBusLocations = function(rawBuses) {
        try {
          if (!map || !window.kakao || !kakao.maps) return;
          
          let buses = rawBuses;
          if (typeof rawBuses === 'string') buses = JSON.parse(rawBuses);
          if (!Array.isArray(buses)) return;

          // Clear old bus markers
          if (Array.isArray(busMarkers)) {
            busMarkers.forEach(function(mk) {
              if (mk && typeof mk.setMap === 'function') mk.setMap(null);
            });
          }
          busMarkers = [];

          buses.forEach(function(bus) {
            const lat = Number(bus.y || bus.lat);
            const lng = Number(bus.x || bus.lng);
            if (!lat || !lng) return;

            const pos = new kakao.maps.LatLng(lat, lng);
            const plate = bus.plainNo || bus.plateNo || '';
            const content = '<div class="bus-marker" style="background:#FFFFFF; border:2.2px solid #E53935; border-radius:12px; padding:2px 7px; font-size:10px; font-weight:bold; color:#E53935; box-shadow:0 2.5px 6px rgba(0,0,0,0.22); white-space:nowrap; z-index:20;">🚌 ' + plate + '</div>';

            const marker = new kakao.maps.CustomOverlay({
              position: pos,
              content: content,
              xAnchor: 0.5,
              yAnchor: 1.1,
              zIndex: 20
            });
            marker.setMap(map);
            busMarkers.push(marker);
          });
        } catch(e) {}
      };

      window.__drawRoute = function(rawPoints) {
        try {
          if (!map || !window.kakao || !kakao.maps) {
            return;
          }

          let points = rawPoints;
          if (typeof rawPoints === 'string') {
            points = JSON.parse(rawPoints);
          }

          if (!Array.isArray(points) || points.length === 0) {
            return;
          }

          const path = [];
          const bounds = new kakao.maps.LatLngBounds();

          points.forEach(function(item) {
            const lat = Number(item && item.lat);
            const lng = Number(item && item.lng);
            if (!Number.isFinite(lat) || !Number.isFinite(lng)) {
              return;
            }
            const position = createLatLng(lat, lng);
            if (!position) {
              return;
            }
            path.push(position);
            bounds.extend(position);
          });

          if (path.length === 0) {
            return;
          }

          clearRouteLines();
          clearRouteMarkers();

          // 0. Border Polyline (Outline)
          const borderPolyline = new kakao.maps.Polyline({
            path: path,
            strokeWeight: 14,
            strokeColor: darkenHexColor('#1F67D8', 45),
            strokeOpacity: 0.35,
            strokeStyle: 'solid',
            zIndex: 0,
          });
          borderPolyline.setMap(map);
          routePolylines.push(borderPolyline);

          // 1. Main Polyline
          routePolyline = new kakao.maps.Polyline({
            path: path,
            strokeWeight: 10,
            strokeColor: '#1F67D8',
            strokeOpacity: 0.65,
            strokeStyle: 'solid',
            zIndex: 1,
          });
          routePolyline.setMap(map);

          const start = points[0];
          const end = points[points.length - 1];
          if (start) {
            createOrMoveStartMarker(Number(start.lat), Number(start.lng));
          }
          if (end) {
            createOrMoveDestinationMarker(Number(end.lat), Number(end.lng));
          }

          if (path.length === 1) {
            map.setCenter(path[0]);
          } else {
            map.setBounds(bounds, 48, 48, 48, 48);
          }

          // Delay visibility update until setBounds finishes
          setTimeout(function() {
            if (map && window.__updateTransitMarkersVisibility) {
               window.__updateTransitMarkersVisibility(map.getLevel());
            }
          }, 150);
        } catch (e) {
          if (typeof MapError !== 'undefined') {
            MapError.postMessage(String(e));
          }
        }
      };

      window.__drawWalkingGeoJson = function(rawGeoJson) {
        try {
          if (!map || !window.kakao || !kakao.maps) {
            return;
          }

          let geoJson = rawGeoJson;
          if (typeof rawGeoJson === 'string') {
            geoJson = JSON.parse(rawGeoJson);
          }

          const features = geoJson && geoJson.features;
          if (!Array.isArray(features) || features.length === 0) {
            return;
          }

          const path = [];
          const bounds = new kakao.maps.LatLngBounds();

          const pushCoord = function(coord) {
            if (!Array.isArray(coord) || coord.length < 2) {
              return;
            }
            const lng = Number(coord[0]);
            const lat = Number(coord[1]);
            if (!Number.isFinite(lat) || !Number.isFinite(lng)) {
              return;
            }
            const position = createLatLng(lat, lng);
            if (!position) {
              return;
            }
            path.push(position);
            bounds.extend(position);
          };

          features.forEach(function(feature) {
            const geometry = feature && feature.geometry;
            if (!geometry) {
              return;
            }

            if (geometry.type === 'LineString' && Array.isArray(geometry.coordinates)) {
              geometry.coordinates.forEach(function(coord) {
                pushCoord(coord);
              });
            }

            if (geometry.type === 'MultiLineString' && Array.isArray(geometry.coordinates)) {
              geometry.coordinates.forEach(function(line) {
                if (Array.isArray(line)) {
                  line.forEach(function(coord) {
                    pushCoord(coord);
                  });
                }
              });
            }
          });

          if (path.length === 0) {
            return;
          }

          clearRouteLines();
          clearRouteMarkers();

          // 0. Border Polyline (Outline)
          const borderPolyline = new kakao.maps.Polyline({
            path: path,
            strokeWeight: 14,
            strokeColor: darkenHexColor('#1F67D8', 45),
            strokeOpacity: 0.3,
            strokeStyle: 'solid',
            zIndex: 0,
          });
          borderPolyline.setMap(map);
          routePolylines.push(borderPolyline);

          // 1. Main Polyline
          routePolyline = new kakao.maps.Polyline({
            path: path,
            strokeWeight: 10,
            strokeColor: '#0315E8',
            strokeOpacity: 0.88,
            strokeStyle: 'shortdot',
            zIndex: 1,
          });
          routePolyline.setMap(map);

          const start = path[0];
          const end = path[path.length - 1];
          if (start) {
            createOrMoveStartMarker(start.getLat(), start.getLng());
          }
          if (end) {
            createOrMoveDestinationMarker(end.getLat(), end.getLng());
          }

          if (path.length === 1) {
            map.setCenter(path[0]);
          } else {
            map.setBounds(bounds, 36, 36, 36, 36);
          }
        } catch (e) {
          if (typeof MapError !== 'undefined') {
            MapError.postMessage(String(e));
          }
        }
      };

      window.__drawSegmentedRoute = function(rawSegments) {
        try {
          if (!map || !window.kakao || !kakao.maps) {
            return;
          }

          let segments = rawSegments;
          if (typeof rawSegments === 'string') {
            segments = JSON.parse(rawSegments);
          }

          if (!Array.isArray(segments) || segments.length === 0) {
            return;
          }

          clearRouteLines();
          clearRouteMarkers();

          const bounds = new kakao.maps.LatLngBounds();
          let firstPoint = null;
          let lastPoint = null;

          segments.forEach(function(segment) {
            const rawPoints = segment && segment.points;
            if (!Array.isArray(rawPoints) || rawPoints.length === 0) {
              return;
            }

            const path = [];
            rawPoints.forEach(function(item) {
              const lat = Number(item && item.lat);
              const lng = Number(item && item.lng);
              if (!Number.isFinite(lat) || !Number.isFinite(lng)) {
                return;
              }
              const position = createLatLng(lat, lng);
              if (!position) {
                return;
              }
              path.push(position);
              bounds.extend(position);
            });

            if (path.length === 0) {
              return;
            }

            if (!firstPoint) {
              firstPoint = path[0];
            }
            lastPoint = path[path.length - 1];

            const color = (segment && segment.color) ? String(segment.color) : '#1F67D8';
            const trafficType = Number(segment && segment.trafficType);

            // 0. Border Polyline (Outline)
            const borderPolyline = new kakao.maps.Polyline({
              path: path,
              strokeWeight: (trafficType === 3 ? 7 : 10) + 4,
              strokeColor: darkenHexColor(color, 45),
              strokeOpacity: trafficType === 3 ? 0 : 0.3, // No border for walking as requested
              strokeStyle: 'solid',
              zIndex: 0,
            });
            borderPolyline.setMap(map);
            routePolylines.push(borderPolyline);

            // 1. Main Polyline
            const polyline = new kakao.maps.Polyline({
              path: path,
              strokeWeight: trafficType === 3 ? 7 : 10,
              strokeColor: color,
              strokeOpacity: 0.68, // Primary color opacity
              strokeStyle: trafficType === 3 ? 'shortdot' : 'solid',
              zIndex: 1,
            });
            polyline.setMap(map);
            routePolylines.push(polyline);
            
            // 2. Adaptive Arrows (to be managed by zoom_changed)
            // No static arrows here anymore. window.__updateAdaptiveArrows will handle it.

            // 3. Add transit marker (icon + text) at the boarding point
            if (trafficType === 1 || trafficType === 2) {
              const boardingPos = path[0];
              const laneName = segment.laneName || '';
              const stationName = segment.startName || '';
              
              const iconEmoji = trafficType === 1 ? '🚇' : '🚌';
              
              const boardingHtml = `
                <div style="position:relative; width:36px; height:36px;">
                  <!-- Circle Icon -->
                  <div style="position:absolute; left:50%; top:50%; width:24px; height:24px; background:\${color}; border-radius:50%; border:3px solid #FFFFFF; box-shadow:0 3px 8px rgba(0,0,0,0.3); transform:translate(-50%, -50%); display:flex; align-items:center; justify-content:center; z-index:2;">
                    <span style="font-size:12px; transform:translateY(-1px);">\${iconEmoji}</span>
                  </div>
                  <div style="position:absolute; left:50%; top:50%; width:24px; height:24px; background:\${color}; border-radius:50%; transform:translate(-50%, -50%); animation:pulseBoarding 2s infinite; z-index:1;"></div>
                  
                  <!-- Top Bubble (Lane Info) -->
                  \${laneName ? `
                    <div style="position:absolute; left:50%; bottom:100%; margin-bottom:8px; transform:translateX(-50%); background:\${color}; color:white; padding:2px 8px; border-radius:8px; font-size:10px; font-weight:bold; white-space:nowrap; box-shadow:0 1px 4px rgba(0,0,0,0.2); border:1.5px solid #FFFFFF; z-index:3;">
                      \${laneName}
                    </div>
                  ` : ''}

                  <!-- Bottom Label (Station Name) -->
                  \${stationName ? `
                    <div style="position:absolute; left:50%; top:100%; margin-top:8px; transform:translateX(-50%); background:rgba(255,255,255,0.95); color:#333333; padding:2px 8px; border-radius:12px; font-size:11px; font-weight:bold; white-space:nowrap; box-shadow:0 2px 6px rgba(0,0,0,0.15); border:1px solid #EEEEEE; z-index:3;">
                      \${stationName}
                    </div>
                  ` : ''}
                </div>
              `;
              
              const boardingMarker = new kakao.maps.CustomOverlay({
                position: boardingPos,
                content: boardingHtml,
                xAnchor: 0.5,
                yAnchor: 0.5,
                zIndex: 6,
              });
              
              // Hide initially
              boardingMarker.setMap(null);
              transitMarkers.push(boardingMarker);

              // 3.1. Add alighting marker (End of transit segment)
              const alightingPos = path[path.length - 1];
              const alightingStationName = segment.endName || '';
              
              if (alightingStationName) {
                const alightingHtml = `
                  <div style="position:relative;">
                    <div style="width:22px; height:22px; background:rgba(255,255,255,0.95); border:2.5px solid \${color}; border-radius:50%; box-shadow:0 2px 5px rgba(0,0,0,0.2); display:flex; align-items:center; justify-content:center;">
                      <div style="width:6px; height:6px; background:\${color}; border-radius:50%;"></div>
                    </div>
                    <!-- Bottom Label (Station Name) -->
                    <div style="position:absolute; left:50%; top:100%; margin-top:6px; transform:translateX(-50%); background:rgba(255,255,255,0.92); color:#444444; padding:2px 7px; border-radius:10px; font-size:10px; font-weight:bold; white-space:nowrap; box-shadow:0 1px 4px rgba(0,0,0,0.15); border:1px solid #EEEEEE; z-index:3;">
                      \${alightingStationName} (하차)
                    </div>
                  </div>
                `;
                
                const alightingMarker = new kakao.maps.CustomOverlay({
                  position: alightingPos,
                  content: alightingHtml,
                  xAnchor: 0.5,
                  yAnchor: 0.5,
                  zIndex: 5,
                });
                
                alightingMarker.setMap(null);
                transitMarkers.push(alightingMarker);
              }
            }

            // 4. Add Walking Start marker
            if (trafficType === 3 && path.length > 0) {
                const walkPos = path[0];
                const walkStartName = segment.startName || '';
                const walkHtml = `
                  <div style="position:relative; display:flex; flex-direction:column; align-items:center;">
                    <div style="width:26px; height:26px; background:#FFFFFF; border-radius:50%; border:2.2px solid #0315E8; display:flex; align-items:center; justify-content:center; box-shadow:0 2px 5px rgba(0,0,0,0.22);">
                      <svg width="18" height="18" viewBox="0 0 24 24" fill="#0315E8">
                        <path d="M13.5 5.5c1.1 0 2-.9 2-2s-.9-2-2-2-2 .9-2 2 .9 2 2 2zM9.8 8.9L7 21.5l2.1.4 1.8-8.2 2.1 2V22h2v-8.3l-2.1-2 1.1-5c1.6 1.1 3.2 1.3 3.2 1.3V6c-1.6 0-3.3-1.1-4.2-2.5l-.9-1.5c-.4-.6-1-.9-1.6-.9-1 0-2.3.8-2.3 2.3 0 .7.3 1.4.7 1.9l2.2 2.1z"/>
                      </svg>
                    </div>
                    \${walkStartName ? `
                      <div style="margin-top:4px; background:rgba(255,255,255,0.92); color:#444444; padding:2px 7px; border-radius:10px; font-size:10px; font-weight:bold; white-space:nowrap; box-shadow:0 1px 4px rgba(0,0,0,0.15); border:1px solid #EEEEEE; z-index:3;">
                        \${walkStartName}
                      </div>
                    ` : ''}
                  </div>
                `;
                const walkMarker = new kakao.maps.CustomOverlay({
                  position: walkPos,
                  content: walkHtml,
                  xAnchor: 0.5,
                  yAnchor: 0.5,
                  zIndex: 4,
                });
                
                // Initially hide to prevent flicker before setBounds
                walkMarker.setMap(null);
                transitMarkers.push(walkMarker);
            }
          });

          window.__lastSegments = segments; 
          window.__updateAdaptiveArrows(map.getLevel());

          if (!firstPoint || !lastPoint) {
            return;
          }

          createOrMoveStartMarker(firstPoint.getLat(), firstPoint.getLng());
          createOrMoveDestinationMarker(lastPoint.getLat(), lastPoint.getLng());

          if (firstPoint.getLat() === lastPoint.getLat() && firstPoint.getLng() === lastPoint.getLng()) {
            map.setCenter(firstPoint);
          } else {
            map.setBounds(bounds, 48, 48, 48, 48);
          }

          // Delay visibility update until setBounds finishes
          setTimeout(function() {
            if (map && window.__updateTransitMarkersVisibility) {
               window.__updateTransitMarkersVisibility(map.getLevel());
            }
          }, 150);
        } catch (e) {
          if (typeof MapError !== 'undefined') {
            MapError.postMessage(String(e));
          }
        }
      };

      window.__updateAdaptiveArrows = function(level) {
        try {
          if (!map || !Array.isArray(window.__lastSegments)) return;

          // Clear existing arrows
          if (Array.isArray(routeArrows)) {
            routeArrows.forEach(function(arrow) {
              if (arrow && arrow.setMap) arrow.setMap(null);
            });
          }
          routeArrows = [];

          // Determine arrow interval based on zoom level (level 1-14)
          // Lower values = More arrows
          let interval = 0;
          if (level <= 2) interval = 2; // Twice as many
          else if (level <= 4) interval = 4;
          else if (level <= 6) interval = 8;
          else if (level <= 8) interval = 16;
          else if (level <= 10) interval = 32;
          
          if (interval === 0) return;

          window.__lastSegments.forEach(function(segment) {
            const trafficType = Number(segment && segment.trafficType);
            if (trafficType === 3) return; // No arrows for walking

            const rawPoints = segment && segment.points;
            if (!Array.isArray(rawPoints) || rawPoints.length < 2) return;

            const path = [];
            rawPoints.forEach(function(item) {
              const p = createLatLng(item.lat, item.lng);
              if (p) path.push(p);
            });

            if (path.length < 2) return;

            for (let i = interval; i < path.length; i += interval) {
                const p1 = path[i - 1];
                const p2 = path[i];
                
                const lat1 = p1.getLat() * Math.PI / 180;
                const lat2 = p2.getLat() * Math.PI / 180;
                const lon1 = p1.getLng() * Math.PI / 180;
                const lon2 = p2.getLng() * Math.PI / 180;
                const y = Math.sin(lon2 - lon1) * Math.cos(lat2);
                const x = Math.cos(lat1) * Math.sin(lat2) - Math.sin(lat1) * Math.cos(lat2) * Math.cos(lon2 - lon1);
                const bearing = (Math.atan2(y, x) * 180 / Math.PI + 360) % 360;

                const arrowHtml = '<div style="width:0;height:0;border-left:4px solid transparent;border-right:4px solid transparent;border-bottom:7px solid rgba(255,255,255,0.9);transform:rotate(' + bearing + 'deg);filter:drop-shadow(0 1px 1px rgba(0,0,0,0.2));"></div>';
                
                const arrowOverlay = new kakao.maps.CustomOverlay({
                  position: p2,
                  content: arrowHtml,
                  xAnchor: 0.5,
                  yAnchor: 0.5,
                  zIndex: 2,
                });
                arrowOverlay.setMap(map);
                routeArrows.push(arrowOverlay);
            }
          });
        } catch (_) {}
      };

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

          kakao.maps.event.addListener(map, 'center_changed', function() {
            const center = map.getCenter();
            if (typeof MapMoved !== 'undefined') {
              MapMoved.postMessage(JSON.stringify({
                lat: center.getLat(),
                lng: center.getLng()
              }));
            }
          });

          function updateTransitMarkersVisibility(level) {
            if (!Array.isArray(transitMarkers)) return;
            // icons visible up to level 9
            // boarding/alighting labels visible up to level 6
            transitMarkers.forEach(function(mk) {
              if (!mk || typeof mk.setMap !== 'function') return;
              
              // We don't have a clean way to distinguish icon-only overlays from label ones here,
              // so we use a common threshold of 8-9 for everything for now, or distinguish by content if possible.
              // Most markers we add are transit icons or labels.
              if (level <= 8) {
                mk.setMap(map);
              } else {
                mk.setMap(null);
              }
            });
          }

          kakao.maps.event.addListener(map, 'zoom_changed', function() {
            const level = map.getLevel();
            updateTransitMarkersVisibility(level);
            window.__updateAdaptiveArrows(level);
          });
          window.__updateTransitMarkersVisibility = updateTransitMarkersVisibility;
          if ($showInitialUserMarker) {
            createOrMoveMarker(initialLat, initialLng);
          }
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

      window.__updateMyLocation = function(lat, lng) {
        try {
          if (!map) return;
          createOrMoveMarker(lat, lng);
        } catch (_) {}
      };

      window.__moveTo = function(lat, lng, zoom) {
        try {
          if (!map) return;
          const position = createLatLng(lat, lng);
          if (!position) {
            return;
          }
          if (typeof zoom === 'number') {
            map.setLevel(zoom);
          }
          map.panTo(position);
        } catch (e) {
          if (typeof MapError !== 'undefined') {
            MapError.postMessage(String(e));
          }
        }
      };

      window.__showDestination = function(lat, lng, zoom) {
        try {
          if (!map) return;
          const position = createLatLng(lat, lng);
          if (!position) {
            return;
          }
          if (typeof zoom === 'number') {
            map.setLevel(zoom);
          }
          createOrMoveDestinationMarker(lat, lng);
          map.panTo(position);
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
