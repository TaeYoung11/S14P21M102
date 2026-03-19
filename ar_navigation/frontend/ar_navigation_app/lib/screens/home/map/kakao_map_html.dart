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
      let destinationOverlay = null;
      let routePolyline = null;
      let routePolylines = [];
      let routeArrows = [];
      let transitMarkers = [];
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

      function createLocationMarkerContent() {
        const marker = document.createElement('div');
        marker.style.position = 'relative';
        marker.style.width = '72px';
        marker.style.height = '72px';
        marker.style.pointerEvents = 'none';

        if (showMarkerLabels) {
          const startLabel = document.createElement('div');
          startLabel.className = 'start-label';
          startLabel.style.position = 'absolute';
          startLabel.style.left = '50%';
          startLabel.style.top = '10%';
          startLabel.style.transform = 'translate(-50%, -100%)';
          startLabel.style.background = '#22A06B';
          startLabel.style.color = '#FFFFFF';
          startLabel.style.padding = '4px 10px';
          startLabel.style.borderRadius = '20px';
          startLabel.style.fontSize = '12px';
          startLabel.style.fontWeight = 'bold';
          startLabel.style.boxShadow = '0 2px 6px rgba(0,0,0,0.2)';
          startLabel.style.whiteSpace = 'nowrap';
          startLabel.innerText = '출발';
          marker.appendChild(startLabel);
        }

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
            zIndex: 10,
          });
          locationOverlay.setMap(map);
        } else {
          // 라벨 상태가 바뀔 수 있으므로 content를 새로 생성해 갱신 (지연 로직 필요시 추가)
          const { marker, headingLayer, fan, arrow } = createLocationMarkerContent();
          locationHeadingLayer = headingLayer;
          locationFovLayer = fan;
          locationArrowLayer = arrow;
          locationOverlay.setContent(marker);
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
        } catch (_) {
        }
      }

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

          routePolyline = new kakao.maps.Polyline({
            path: path,
            strokeWeight: 6,
            strokeColor: '#1F67D8',
            strokeOpacity: 0.88,
            strokeStyle: 'solid',
            endArrow: true,
          });
          routePolyline.setMap(map);

          const start = points[0];
          const end = points[points.length - 1];
          if (start) {
            createOrMoveMarker(Number(start.lat), Number(start.lng));
          }
          if (end) {
            createOrMoveDestinationMarker(Number(end.lat), Number(end.lng));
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

          routePolyline = new kakao.maps.Polyline({
            path: path,
            strokeWeight: 6,
            strokeColor: '#1F67D8',
            strokeOpacity: 0.9,
            strokeStyle: 'solid',
            endArrow: true,
          });
          routePolyline.setMap(map);

          const start = path[0];
          const end = path[path.length - 1];
          if (start) {
            createOrMoveMarker(start.getLat(), start.getLng());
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

            // 1. Thick Polyline
            const polyline = new kakao.maps.Polyline({
              path: path,
              strokeWeight: trafficType === 3 ? 7 : 10,
              strokeColor: color,
              strokeOpacity: trafficType === 3 ? 0.9 : 0.88,
              strokeStyle: trafficType === 3 ? 'shortdot' : 'solid',
              endArrow: false,
            });
            polyline.setMap(map);
            routePolylines.push(polyline);

            // 2. Draw directional arrows (dots/arrows) along the path for transit
            if (trafficType !== 3 && path.length > 2) {
              const arrowColor = '#FFFFFF';
              const interval = 10; // Draw every N points
              for (let i = interval; i < path.length; i += interval) {
                const p1 = path[i - 1];
                const p2 = path[i];
                
                // Calculate bearing for rotation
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
            }

            // 3. Add transit marker (icon + text) at the boarding point
            if (trafficType === 1 || trafficType === 2) {
              const boardingPos = path[0];
              const laneName = segment.laneName || '';
              
              const iconEmoji = trafficType === 1 ? '🚇' : '🚌';
              
              const boardingHtml = `
                <div style="position:relative; width:36px; height:36px;">
                  <div style="position:absolute; left:50%; top:50%; width:24px; height:24px; background:\${color}; border-radius:50%; border:3px solid #FFFFFF; box-shadow:0 3px 8px rgba(0,0,0,0.3); transform:translate(-50%, -50%); display:flex; align-items:center; justify-content:center; z-index:2;">
                    <span style="font-size:12px; transform:translateY(-1px);">\${iconEmoji}</span>
                  </div>
                  <div style="position:absolute; left:50%; top:50%; width:24px; height:24px; background:\${color}; border-radius:50%; transform:translate(-50%, -50%); animation:pulseBoarding 2s infinite; z-index:1;"></div>
                  
                  \${laneName ? `
                    <div style="position:absolute; left:50%; top:-12px; transform:translateX(-50%); background:\${color}; color:white; padding:2px 8px; border-radius:8px; font-size:10px; font-weight:bold; white-space:nowrap; box-shadow:0 1px 4px rgba(0,0,0,0.2); border:1.5px solid #FFFFFF; z-index:3;">
                      \${laneName}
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
              
              const currentZoom = map.getLevel();
              if (currentZoom > 5) {
                 boardingMarker.setMap(null);
              } else {
                 boardingMarker.setMap(map);
              }
              transitMarkers.push(boardingMarker);
            }

            // 4. Add Walking Start marker
            if (trafficType === 3 && path.length > 0) {
                const walkPos = path[0];
                const walkHtml = `
                  <div style="width:28px; height:28px; background:#4A90E2; border-radius:50%; border:3px solid #FFFFFF; box-shadow:0 3px 8px rgba(0,0,0,0.2); display:flex; align-items:center; justify-content:center;">
                    <span style="font-size:14px;">🚶</span>
                  </div>
                `;
                const walkMarker = new kakao.maps.CustomOverlay({
                  position: walkPos,
                  content: walkHtml,
                  xAnchor: 0.5,
                  yAnchor: 0.5,
                  zIndex: 4,
                });
                
                const currentZoom = map.getLevel();
                if (currentZoom > 5) {
                   walkMarker.setMap(null);
                } else {
                   walkMarker.setMap(map);
                }
                transitMarkers.push(walkMarker);
            }
          });

          if (!firstPoint || !lastPoint) {
            return;
          }

          createOrMoveMarker(firstPoint.getLat(), firstPoint.getLng());
          createOrMoveDestinationMarker(lastPoint.getLat(), lastPoint.getLng());

          if (firstPoint.getLat() === lastPoint.getLat() && firstPoint.getLng() === lastPoint.getLng()) {
            map.setCenter(firstPoint);
          } else {
            map.setBounds(bounds, 36, 36, 36, 36);
          }
        } catch (e) {
          if (typeof MapError !== 'undefined') {
            MapError.postMessage(String(e));
          }
        }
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

          kakao.maps.event.addListener(map, 'zoom_changed', function() {
            const level = map.getLevel();
            // level 4 or lower (more zoomed in) -> show transit markers
            const isZoomedIn = level <= 4; 
            if (Array.isArray(transitMarkers)) {
              transitMarkers.forEach(function(mk) {
                if (isZoomedIn) {
                  mk.setMap(map);
                } else {
                  mk.setMap(null);
                }
              });
            }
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
