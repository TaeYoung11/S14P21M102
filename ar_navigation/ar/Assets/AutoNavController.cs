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
    public Camera arCamera;

    [Header("Navigation Settings")]
    public string apiBaseUrl = "http://YOUR_BACKEND_IP:PORT";
    public double defaultAltitude = 82.0; // WGS84 기본 고도 (폴백용)

    [Header("Altitude Settings")]
    [Tooltip("true: 카메라 고도 기준 상대 배치 / false: 고정 고도(defaultAltitude)")]
    public bool useRelativeAltitude = true;
    [Tooltip("지면에서 경로를 띄울 높이 (미터). 보행자 발 근처에 표시.")]
    public float groundOffset = 0.3f;
    [Tooltip("보행자 눈높이 (카메라로부터 지면까지 거리)")]
    public float eyeHeight = 1.5f;

    [Header("Rendering")]
    [Tooltip("AR 카메라 far clip plane (미터)")]
    public float cameraFarClip = 500f;
    [Tooltip("경로 라인 너비")]
    public float lineWidth = 0.5f;
    [Tooltip("경로 라인 색상")]
    public Color lineColor = Color.cyan;
    [Tooltip("회전 구간 보간 포인트 수 (0이면 보간 없음)")]
    public int curveSubdivisions = 5;

    [Header("Destination (목적지 좌표)")]
    public double destLongitude = 127.037241;
    public double destLatitude = 37.500482;

    [Header("Visuals")]
    public GameObject waypointPrefab;
    public Material lineMaterial;

    [Header("UI")]
    public Text statusText;

    // 내부 상태
    private List<GameObject> _spawnedWaypoints = new List<GameObject>();
    private LineRenderer _lineRenderer;
    private bool _isNavigating = false;
    private bool _vpsReady = false;
    private double _cameraAltitudeAtStart = 0; // VPS 시작 시 카메라 WGS84 고도

    /// <summary>
    /// VPS(Visual Positioning System)가 준비되었는지 여부.
    /// FlutterBridge에서 좌표 수신 시 VPS 대기 로직에 사용됩니다.
    /// </summary>
    public bool IsVpsReady => _vpsReady;

    void Start()
    {
        if (earthManager == null)
            earthManager = FindObjectOfType<AREarthManager>();
        if (anchorManager == null)
            anchorManager = FindObjectOfType<ARAnchorManager>();
        if (arCamera == null)
            arCamera = Camera.main;

        // AR 카메라 렌더링 거리 확장
        if (arCamera != null)
        {
            arCamera.farClipPlane = cameraFarClip;
            Debug.Log($"[AutoNav] 카메라 far clip: {cameraFarClip}m");
        }

        // LineRenderer 초기화
        _lineRenderer = gameObject.AddComponent<LineRenderer>();
        _lineRenderer.startWidth = lineWidth;
        _lineRenderer.endWidth = lineWidth;
        _lineRenderer.startColor = lineColor;
        _lineRenderer.endColor = lineColor;
        _lineRenderer.useWorldSpace = true;
        _lineRenderer.numCornerVertices = 5;  // 코너 부드럽게
        _lineRenderer.numCapVertices = 3;     // 끝부분 라운드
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
                _cameraAltitudeAtStart = pose.Altitude;
                Debug.Log($"[AutoNav] VPS 카메라 고도: {pose.Altitude:F2}m (WGS84)");
                SetStatus($"VPS OK! H:{pose.HorizontalAccuracy:F1}m Alt:{pose.Altitude:F1}m\n" +
                          $"[경로 요청] 버튼을 누르세요.");
            }
        }

        UpdateLine();
    }

    /// <summary>
    /// 현재 카메라 고도를 기준으로 웨이포인트 배치 고도를 계산합니다.
    /// 카메라 WGS84 고도 - 눈높이 + 지면 오프셋 = 지면 근처 고도
    /// </summary>
    private double CalculateAnchorAltitude()
    {
        if (!useRelativeAltitude || _cameraAltitudeAtStart == 0)
            return defaultAltitude;

        // 최신 카메라 고도 사용 (VPS가 계속 추적 중이면 더 정확)
        double cameraAlt = _cameraAltitudeAtStart;
        if (earthManager.EarthTrackingState == TrackingState.Tracking)
        {
            cameraAlt = earthManager.CameraGeospatialPose.Altitude;
        }

        // 카메라 고도 - 눈높이 = 지면 고도, + 오프셋 = 경로 표시 높이
        double groundAltitude = cameraAlt - eyeHeight + groundOffset;
        Debug.Log($"[AutoNav] 고도 계산: 카메라={cameraAlt:F2} 지면={groundAltitude:F2}");
        return groundAltitude;
    }

    /// <summary>
    /// 백엔드 /api/route/walking API로 도보 경로를 받아 앵커를 배치합니다.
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

        string url = $"{apiBaseUrl}/api/route/walking" +
                     $"?sx={pose.Longitude}&sy={pose.Latitude}" +
                     $"&ex={destLongitude}&ey={destLatitude}";

        Debug.Log($"[AutoNav] 경로 요청: {url}");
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

        // 목적지 좌표 업데이트
        destLatitude = endLat;
        destLongitude = endLon;

        string url = $"{apiBaseUrl}/api/route/walking" +
                     $"?sx={startLon}&sy={startLat}" +
                     $"&ex={endLon}&ey={endLat}";

        Debug.Log($"[AutoNav] 경로 요청 (직접 좌표): {url}");
        Debug.Log($"[AutoNav] 출발: ({startLat:F6}, {startLon:F6}) → 도착: ({endLat:F6}, {endLon:F6})");
        StartCoroutine(FetchAndPlaceRoute(url));
    }

    IEnumerator FetchAndPlaceRoute(string url)
    {
        using (UnityWebRequest req = UnityWebRequest.Get(url))
        {
            req.timeout = 15;
            yield return req.SendWebRequest();

            if (req.result != UnityWebRequest.Result.Success)
            {
                SetStatus($"API 오류: {req.error}");
                Debug.LogError($"[AutoNav] API 실패: {req.error}\nURL: {url}");
                yield break;
            }

            string json = req.downloadHandler.text;
            Debug.Log($"[AutoNav] API 응답 길이: {json.Length}자");

            List<WaypointCoord> coords = ParseGeoJsonCoordinates(json);

            if (coords == null || coords.Count == 0)
            {
                SetStatus("경로 좌표가 비어있습니다.\n응답을 확인하세요.");
                Debug.LogError($"[AutoNav] 파싱 결과 비어있음. 응답: {json.Substring(0, Math.Min(500, json.Length))}");
                yield break;
            }

            Debug.Log($"[AutoNav] 파싱 완료: 좌표 {coords.Count}개");
            for (int i = 0; i < Math.Min(5, coords.Count); i++)
            {
                Debug.Log($"[AutoNav]   [{i}] lat={coords[i].latitude:F6} lon={coords[i].longitude:F6}");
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

            Debug.Log($"[AutoNav] features 수: {features.Count}");

            foreach (JObject feature in features)
            {
                JObject geometry = feature["geometry"] as JObject;
                if (geometry == null) continue;

                string geoType = geometry["type"]?.ToString();
                JArray coordinates = geometry["coordinates"] as JArray;
                if (coordinates == null) continue;

                if (geoType == "LineString")
                {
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
            Debug.LogError($"[AutoNav] JSON 파싱 오류: {e.Message}\n{e.StackTrace}");
            SetStatus($"파싱 오류: {e.Message}");
        }

        // 중복 좌표 제거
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

        // 카메라 기준 지면 고도 계산
        double anchorAltitude = CalculateAnchorAltitude();
        Debug.Log($"[AutoNav] 앵커 배치 고도: {anchorAltitude:F2}m (WGS84)");

        for (int i = 0; i < coords.Count; i++)
        {
            var c = coords[i];

            // 고도 결정: API 제공값 > 상대 고도 > 기본값
            double alt;
            if (c.altitude > 0)
                alt = c.altitude;
            else
                alt = anchorAltitude;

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
                Debug.LogWarning($"[AutoNav] 앵커 실패 [{i}]: ({c.latitude:F6}, {c.longitude:F6}, {alt:F2})");
            }

            if (i % 10 == 0)
            {
                SetStatus($"앵커 배치 중... {i + 1}/{coords.Count}");
                yield return null;
            }
        }

        SetStatus($"경로 표시 완료!\n앵커 {success}개 (실패: {fail})\n고도: {anchorAltitude:F1}m");
        Debug.Log($"[AutoNav] 배치 완료: 성공={success} 실패={fail}");
    }

    /// <summary>
    /// 라인 업데이트. 회전 구간에서 Catmull-Rom 보간으로 부드러운 곡선 생성.
    /// </summary>
    void UpdateLine()
    {
        if (_spawnedWaypoints.Count < 2)
        {
            _lineRenderer.positionCount = 0;
            return;
        }

        _spawnedWaypoints.RemoveAll(wp => wp == null);

        if (_spawnedWaypoints.Count < 2)
        {
            _lineRenderer.positionCount = 0;
            return;
        }

        if (curveSubdivisions <= 0)
        {
            // 보간 없이 직선 연결
            _lineRenderer.positionCount = _spawnedWaypoints.Count;
            for (int i = 0; i < _spawnedWaypoints.Count; i++)
            {
                _lineRenderer.SetPosition(i, _spawnedWaypoints[i].transform.position);
            }
        }
        else
        {
            // Catmull-Rom 스플라인 보간으로 부드러운 곡선
            List<Vector3> smoothPoints = GenerateCatmullRomPath();
            _lineRenderer.positionCount = smoothPoints.Count;
            for (int i = 0; i < smoothPoints.Count; i++)
            {
                _lineRenderer.SetPosition(i, smoothPoints[i]);
            }
        }
    }

    /// <summary>
    /// Catmull-Rom 스플라인으로 웨이포인트 사이를 부드럽게 보간합니다.
    /// 회전 구간에서 경로가 자연스럽게 곡선으로 표시됩니다.
    /// </summary>
    List<Vector3> GenerateCatmullRomPath()
    {
        var points = new List<Vector3>();
        int count = _spawnedWaypoints.Count;

        for (int i = 0; i < count - 1; i++)
        {
            Vector3 p0 = _spawnedWaypoints[Mathf.Max(i - 1, 0)].transform.position;
            Vector3 p1 = _spawnedWaypoints[i].transform.position;
            Vector3 p2 = _spawnedWaypoints[i + 1].transform.position;
            Vector3 p3 = _spawnedWaypoints[Mathf.Min(i + 2, count - 1)].transform.position;

            // 두 점 사이의 각도가 큰 경우(회전 구간)만 보간
            if (i > 0 && i < count - 1)
            {
                Vector3 dir1 = (p1 - p0).normalized;
                Vector3 dir2 = (p2 - p1).normalized;
                float angle = Vector3.Angle(dir1, dir2);

                if (angle < 10f)
                {
                    // 거의 직선 → 보간 불필요
                    points.Add(p1);
                    continue;
                }
            }

            for (int j = 0; j < curveSubdivisions; j++)
            {
                float t = (float)j / curveSubdivisions;
                points.Add(CatmullRom(p0, p1, p2, p3, t));
            }
        }

        // 마지막 점 추가
        if (count > 0)
            points.Add(_spawnedWaypoints[count - 1].transform.position);

        return points;
    }

    /// <summary>
    /// Catmull-Rom 보간 함수
    /// </summary>
    Vector3 CatmullRom(Vector3 p0, Vector3 p1, Vector3 p2, Vector3 p3, float t)
    {
        float t2 = t * t;
        float t3 = t2 * t;

        return 0.5f * (
            (2f * p1) +
            (-p0 + p2) * t +
            (2f * p0 - 5f * p1 + 4f * p2 - p3) * t2 +
            (-p0 + 3f * p1 - 3f * p2 + p3) * t3
        );
    }

    /// <summary>
    /// 현재 경로를 삭제합니다.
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
    public double altitude; // 0이면 카메라 기준 상대 고도 사용
}
