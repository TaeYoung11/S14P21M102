using System.Collections;
using UnityEngine;
using Newtonsoft.Json.Linq;

/// <summary>
/// Flutter ↔ Unity 메시지 브릿지.
///
/// 두 가지 방식으로 좌표를 수신합니다:
/// 1. UnitySendMessage (독립 Activity 실행 시) - UnityPlayerActivity가 Intent extras를 읽어 전달
/// 2. flutter_unity_widget의 postMessage (임베딩 시)
///
/// 사용법:
/// 1. 씬에 빈 GameObject를 만들고 이름을 "FlutterBridge"로 설정
/// 2. 이 스크립트를 해당 GameObject에 부착
/// 3. AutoNavController 참조를 연결
/// </summary>
public class FlutterBridge : MonoBehaviour
{
    [Header("References")]
    public AutoNavController navController;

    // VPS 대기 후 자동 재시도용 좌표 캐시
    private string _pendingJson = null;
    private int _retryCount = 0;
    private const int MAX_RETRIES = 10;
    private const float RETRY_INTERVAL = 2.0f;

    void Awake()
    {
        // FlutterBridge GameObject가 씬 전환 시에도 유지되도록 설정
        DontDestroyOnLoad(gameObject);

        if (navController == null)
            navController = FindObjectOfType<AutoNavController>();
    }

    /// <summary>
    /// Flutter에서 좌표 JSON을 수신하여 AR 경로 안내를 시작합니다.
    /// UnitySendMessage 또는 flutter_unity_widget의 postMessage로 호출됩니다.
    ///
    /// JSON 형식: {"startLat":37.5,"startLon":127.0,"endLat":37.5,"endLon":127.0}
    /// </summary>
    public void ReceiveCoordinates(string json)
    {
        Debug.Log($"[FlutterBridge] 데이터 수신: {json}");

        if (navController == null)
        {
            navController = FindObjectOfType<AutoNavController>();
            if (navController == null)
            {
                Debug.LogError("[FlutterBridge] AutoNavController를 찾을 수 없습니다.");
                SendToFlutter("error", "AutoNavController not found");
                return;
            }
        }

        try
        {
            JObject data = JObject.Parse(json);
            double startLat = data["startLat"]?.Value<double>() ?? 0;
            double startLon = data["startLon"]?.Value<double>() ?? 0;
            double endLat = data["endLat"]?.Value<double>() ?? 0;
            double endLon = data["endLon"]?.Value<double>() ?? 0;

            // 목적지 좌표 업데이트
            navController.destLatitude = endLat;
            navController.destLongitude = endLon;

            // Flutter에서 직접 전달한 waypoints가 있는지 확인
            JArray waypoints = data["waypoints"] as JArray;
            if (waypoints != null && waypoints.Count > 0)
            {
                Debug.Log($"[FlutterBridge] {waypoints.Count}개의 직접 경로(waypoints) 수신");
                List<WaypointCoord> coords = new List<WaypointCoord>();
                foreach (var wp in waypoints)
                {
                    coords.Add(new WaypointCoord
                    {
                        latitude = wp["lat"]?.Value<double>() ?? 0,
                        longitude = wp["lng"]?.Value<double>() ?? 0,
                        altitude = 0 // AutoNavController에서 지면 고도로 자동 계산됨
                    });
                }

                if (navController.IsVpsReady)
                {
                    navController.PlaceAnchorsFromCoordinates(coords);
                    _pendingJson = null;
                }
                else
                {
                    Debug.Log("[FlutterBridge] VPS 미준비 - 경로 배치 예약");
                    _pendingJson = json;
                    _retryCount = 0;
                    StopAllCoroutines();
                    StartCoroutine(RetryWhenVpsReady());
                }
            }
            else
            {
                // waypoints가 없으면 기존 방식(API 요청)으로 진행
                Debug.Log("[FlutterBridge] waypoints 없음 - 기존 API 요청 수행");
                navController.RequestWalkingRoute(startLat, startLon, endLat, endLon);
                
                if (!navController.IsVpsReady)
                {
                    _pendingJson = json;
                    _retryCount = 0;
                    StopAllCoroutines();
                    StartCoroutine(RetryWhenVpsReady());
                }
            }

            SendToFlutter("route_processed", "ok");
        }
        catch (System.Exception e)
        {
            Debug.LogError($"[FlutterBridge] JSON 파싱 오류: {e.Message}");
            SendToFlutter("error", e.Message);
        }
    }

    /// <summary>
    /// VPS가 준비될 때까지 대기 후 좌표를 재전송합니다.
    /// </summary>
    private IEnumerator RetryWhenVpsReady()
    {
        while (_pendingJson != null && _retryCount < MAX_RETRIES)
        {
            yield return new WaitForSeconds(RETRY_INTERVAL);
            _retryCount++;

            if (navController != null && navController.IsVpsReady && _pendingJson != null)
            {
                Debug.Log($"[FlutterBridge] VPS 준비됨 - 좌표 재전송 (시도 {_retryCount})");
                string json = _pendingJson;
                _pendingJson = null;
                ReceiveCoordinates(json);
                yield break;
            }

            Debug.Log($"[FlutterBridge] VPS 대기 중... ({_retryCount}/{MAX_RETRIES})");
        }

        if (_pendingJson != null)
        {
            Debug.LogWarning("[FlutterBridge] VPS 대기 타임아웃 - 좌표 재전송 포기");
            _pendingJson = null;
        }
    }

    /// <summary>
    /// Flutter에서 경로 초기화 명령을 수신합니다.
    /// </summary>
    public void ClearRoute(string _)
    {
        Debug.Log("[FlutterBridge] 경로 초기화 요청");
        _pendingJson = null; // 대기 중인 재시도도 취소

        if (navController != null)
        {
            navController.ClearRoute();
            SendToFlutter("route_cleared", "ok");
        }
    }

    /// <summary>
    /// Unity → Flutter로 메시지를 전송합니다.
    /// flutter_unity_widget의 onUnityMessage 콜백으로 수신됩니다.
    /// 독립 Activity 실행 시에는 로그만 출력됩니다.
    /// </summary>
    private void SendToFlutter(string type, string message)
    {
        string json = $"{{\"type\":\"{type}\",\"message\":\"{message}\"}}";
        Debug.Log($"[FlutterBridge] Flutter로 전송: {json}");

        try
        {
            UnityMessageManager.Instance.SendMessageToFlutter(json);
        }
        catch (System.Exception e)
        {
            Debug.LogWarning($"[FlutterBridge] Flutter 전송 실패 (독립 실행 모드): {e.Message}");
        }
    }
}
