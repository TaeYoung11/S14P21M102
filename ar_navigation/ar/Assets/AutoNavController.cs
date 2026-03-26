using System;
using System.Collections;
using System.Collections.Generic;
using UnityEngine;
using UnityEngine.UI;
using UnityEngine.Networking;
using UnityEngine.XR.ARFoundation;
using UnityEngine.XR.ARSubsystems;
using Google.XR.ARCoreExtensions;
using Newtonsoft.Json.Linq;

public class AutoNavController : MonoBehaviour
{
    [Header("AR References")]
    public AREarthManager earthManager;
    public ARAnchorManager anchorManager;

    [Header("Navigation Settings")]
    public string apiBaseUrl = "http://YOUR_BACKEND_IP:PORT";
    public double defaultAltitude = 82.0; // WGS84 기본 고도

    [Header("Destination (목적지 좌표)")]
    public double destLongitude = 127.037241; // 역삼역 1번 출구 기본값
    public double destLatitude = 37.500482;

    [Header("Visuals")]
    public GameObject waypointPrefab; // null이면 기본 Sphere 생성
    public Material lineMaterial;
    public float lineWidth = 0.3f;
    public Color lineColor = Color.cyan;

    [Header("UI")]
    public Text statusText;

    // 내부 상태
    private List<GameObject> _spawnedWaypoints = new List<GameObject>();
    private LineRenderer _lineRenderer;
    private bool _isNavigating = false;
    private bool _vpsReady = false;

    void Start()
    {
        if (earthManager == null)
            earthManager = FindObjectOfType<AREarthManager>();
        if (anchorManager == null)
            anchorManager = FindObjectOfType<ARAnchorManager>();

        _lineRenderer = gameObject.AddComponent<LineRenderer>();
        _lineRenderer.startWidth = lineWidth;
        _lineRenderer.endWidth = lineWidth;
        _lineRenderer.startColor = lineColor;
        _lineRenderer.endColor = lineColor;
        if (lineMaterial != null)
            _lineRenderer.material = lineMaterial;
        _lineRenderer.positionCount = 0;

        SetStatus("VPS 초기화 대기 중...");
    }

    void Update()
    {
        if (earthManager == null || anchorManager == null) return;

        if (earthManager.EarthState == EarthState.Enabled &&
            earthManager.EarthTrackingState == TrackingState.Tracking)
        {
            if (!_vpsReady)
            {
                _vpsReady = true;
                var pose = earthManager.CameraGeospatialPose;
                SetStatus($"VPS OK! H:{pose.HorizontalAccuracy:F1}m\n" +
                          $"[경로 요청] 버튼을 누르세요.");
            }
        }

        UpdateLine();
    }

    /// <summary>
    /// 백엔드 /api/route/walking API로 도보 경로를 받아 앵커를 배치합니다.
    /// UI 버튼의 OnClick에 연결하세요.
    /// </summary>
    public void RequestWalkingRoute()
    {
        if (!_vpsReady)
        {
            SetStatus("VPS가 아직 준비되지 않았습니다.\n주변을 천천히 비춰주세요.");
            return;
        }

        ClearRoute();

        var pose = earthManager.CameraGeospatialPose;
        SetStatus("도보 경로 요청 중...");

        // /api/route/walking?sx=경도&sy=위도&ex=경도&ey=위도
        string url = $"{apiBaseUrl}/api/route/walking" +
                     $"?sx={pose.Longitude}&sy={pose.Latitude}" +
                     $"&ex={destLongitude}&ey={destLatitude}";

        StartCoroutine(FetchAndPlaceRoute(url));
    }

    /// <summary>
    /// 출발/도착 좌표를 직접 지정해서 경로를 요청합니다.
    /// </summary>
    public void RequestWalkingRoute(double startLat, double startLon,
                                     double endLat, double endLon)
    {
        if (!_vpsReady)
        {
            SetStatus("VPS가 아직 준비되지 않았습니다.");
            return;
        }

        ClearRoute();
        SetStatus("도보 경로 요청 중...");

        string url = $"{apiBaseUrl}/api/route/walking" +
                     $"?sx={startLon}&sy={startLat}" +
                     $"&ex={endLon}&ey={endLat}";

        StartCoroutine(FetchAndPlaceRoute(url));
    }

    IEnumerator FetchAndPlaceRoute(string url)
    {
        using (UnityWebRequest req = UnityWebRequest.Get(url))
        {
            req.timeout = 10;
            yield return req.SendWebRequest();

            if (req.result != UnityWebRequest.Result.Success)
            {
                SetStatus($"API 오류: {req.error}\nURL: {url}");
                yield break;
            }

            string json = req.downloadHandler.text;
            List<WaypointCoord> coords = ParseGeoJsonCoordinates(json);

            if (coords == null || coords.Count == 0)
            {
                SetStatus("경로 좌표가 비어있습니다.\n응답을 확인하세요.");
                yield break;
            }

            SetStatus($"좌표 {coords.Count}개 수신. 앵커 배치 중...");
            yield return PlaceAnchorsCoroutine(coords);
        }
    }

    /// <summary>
    /// TMap GeoJSON 응답에서 LineString 좌표를 추출합니다.
    /// GeoJSON 좌표 순서: [경도, 위도]
    /// </summary>
    List<WaypointCoord> ParseGeoJsonCoordinates(string json)
    {
        var coords = new List<WaypointCoord>();

        try
        {
            JObject root = JObject.Parse(json);
            JArray features = root["features"] as JArray;

            if (features == null)
            {
                Debug.LogError("[AutoNav] features 배열이 없습니다.");
                return coords;
            }

            foreach (JObject feature in features)
            {
                JObject geometry = feature["geometry"] as JObject;
                if (geometry == null) continue;

                string geoType = geometry["type"]?.ToString();
                JArray coordinates = geometry["coordinates"] as JArray;
                if (coordinates == null) continue;

                if (geoType == "LineString")
                {
                    // [[경도, 위도], [경도, 위도], ...]
                    foreach (JArray point in coordinates)
                    {
                        if (point.Count >= 2)
                        {
                            coords.Add(new WaypointCoord
                            {
                                longitude = point[0].Value<double>(),
                                latitude = point[1].Value<double>(),
                                altitude = point.Count >= 3 ? point[2].Value<double>() : 0
                            });
                        }
                    }
                }
                else if (geoType == "Point")
                {
                    // [경도, 위도]
                    if (coordinates.Count >= 2)
                    {
                        coords.Add(new WaypointCoord
                        {
                            longitude = coordinates[0].Value<double>(),
                            latitude = coordinates[1].Value<double>(),
                            altitude = coordinates.Count >= 3 ? coordinates[2].Value<double>() : 0
                        });
                    }
                }
            }
        }
        catch (Exception e)
        {
            Debug.LogError($"[AutoNav] JSON 파싱 오류: {e.Message}");
            SetStatus($"파싱 오류: {e.Message}");
        }

        // 중복 좌표 제거 (연속으로 같은 좌표가 오는 경우)
        var filtered = new List<WaypointCoord>();
        for (int i = 0; i < coords.Count; i++)
        {
            if (i == 0 || !IsSamePosition(coords[i], coords[i - 1]))
                filtered.Add(coords[i]);
        }

        return filtered;
    }

    bool IsSamePosition(WaypointCoord a, WaypointCoord b)
    {
        return Math.Abs(a.latitude - b.latitude) < 0.000001 &&
               Math.Abs(a.longitude - b.longitude) < 0.000001;
    }

    /// <summary>
    /// 좌표 리스트를 직접 전달하여 앵커를 배치합니다.
    /// </summary>
    public void PlaceAnchorsFromCoordinates(List<WaypointCoord> coords)
    {
        if (!_vpsReady)
        {
            SetStatus("VPS가 아직 준비되지 않았습니다.");
            return;
        }

        ClearRoute();
        StartCoroutine(PlaceAnchorsCoroutine(coords));
    }

    IEnumerator PlaceAnchorsCoroutine(List<WaypointCoord> coords)
    {
        _isNavigating = true;
        int success = 0;
        int fail = 0;

        for (int i = 0; i < coords.Count; i++)
        {
            var c = coords[i];

            // 고도: API에서 제공하면 사용, 없으면 defaultAltitude
            double alt = c.altitude > 0 ? c.altitude : defaultAltitude;

            ARGeospatialAnchor anchor = anchorManager.AddAnchor(
                c.latitude, c.longitude, alt, Quaternion.identity);

            if (anchor != null)
            {
                GameObject wp;
                if (waypointPrefab != null)
                {
                    wp = Instantiate(waypointPrefab, anchor.transform);
                }
                else
                {
                    wp = GameObject.CreatePrimitive(PrimitiveType.Sphere);
                    wp.transform.SetParent(anchor.transform, false);
                    wp.transform.localScale = Vector3.one * 0.5f;

                    // 기본 색상 설정
                    var renderer = wp.GetComponent<Renderer>();
                    if (renderer != null)
                        renderer.material.color = lineColor;
                }

                wp.transform.localPosition = Vector3.zero;
                _spawnedWaypoints.Add(wp);
                success++;
            }
            else
            {
                fail++;
            }

            if (i % 10 == 0)
            {
                SetStatus($"앵커 배치 중... {i + 1}/{coords.Count}");
                yield return null;
            }
        }

        SetStatus($"경로 표시 완료!\n앵커 {success}개 (실패: {fail})");
    }

    void UpdateLine()
    {
        if (_spawnedWaypoints.Count < 2)
        {
            _lineRenderer.positionCount = 0;
            return;
        }

        _spawnedWaypoints.RemoveAll(wp => wp == null);

        _lineRenderer.positionCount = _spawnedWaypoints.Count;
        for (int i = 0; i < _spawnedWaypoints.Count; i++)
        {
            _lineRenderer.SetPosition(i, _spawnedWaypoints[i].transform.position);
        }
    }

    /// <summary>
    /// 현재 경로를 삭제합니다. UI 버튼에 연결할 수 있습니다.
    /// </summary>
    public void ClearRoute()
    {
        foreach (var wp in _spawnedWaypoints)
        {
            if (wp != null)
            {
                var parentAnchor = wp.GetComponentInParent<ARGeospatialAnchor>();
                if (parentAnchor != null)
                    Destroy(parentAnchor.gameObject);
                else
                    Destroy(wp);
            }
        }

        _spawnedWaypoints.Clear();
        _lineRenderer.positionCount = 0;
        _isNavigating = false;
    }

    void SetStatus(string msg)
    {
        if (statusText != null)
            statusText.text = msg;
        Debug.Log($"[AutoNav] {msg}");
    }
}

[Serializable]
public class WaypointCoord
{
    public double latitude;
    public double longitude;
    public double altitude; // 0이면 defaultAltitude 사용
}
