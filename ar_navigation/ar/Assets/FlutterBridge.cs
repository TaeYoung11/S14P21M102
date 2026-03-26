using UnityEngine;
using Newtonsoft.Json.Linq;

/// <summary>
/// Flutter ↔ Unity 메시지 브릿지.
/// flutter_unity_widget의 postMessage()로 전달된 메시지를 수신하여
/// AutoNavController에 좌표를 전달합니다.
///
/// 사용법:
/// 1. 씬에 빈 GameObject를 만들고 이름을 "FlutterBridge"로 설정
/// 2. 이 스크립트를 해당 GameObject에 부착
/// 3. AutoNavController 참조를 연결
///
/// Flutter 측 호출 예시 (flutter_unity_widget):
///   unityWidgetController.postMessage(
///     'FlutterBridge',        // GameObject 이름
///     'ReceiveCoordinates',   // 메서드 이름
///     jsonEncode({
///       'startLat': 37.501484,
///       'startLon': 127.039514,
///       'endLat': 37.500482,
///       'endLon': 127.037241,
///     }),
///   );
/// </summary>
public class FlutterBridge : MonoBehaviour
{
    [Header("References")]
    public AutoNavController navController;

    void Awake()
    {
        // FlutterBridge GameObject가 씬 전환 시에도 유지되도록 설정
        DontDestroyOnLoad(gameObject);

        if (navController == null)
            navController = FindObjectOfType<AutoNavController>();
    }

    /// <summary>
    /// Flutter에서 좌표 JSON을 수신하여 AR 경로 안내를 시작합니다.
    /// flutter_unity_widget의 postMessage로 호출됩니다.
    ///
    /// JSON 형식: {"startLat":37.5,"startLon":127.0,"endLat":37.5,"endLon":127.0}
    /// </summary>
    public void ReceiveCoordinates(string json)
    {
        Debug.Log($"[FlutterBridge] 좌표 수신: {json}");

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
            double startLat = data["startLat"].Value<double>();
            double startLon = data["startLon"].Value<double>();
            double endLat = data["endLat"].Value<double>();
            double endLon = data["endLon"].Value<double>();

            // 목적지 좌표 업데이트
            navController.destLatitude = endLat;
            navController.destLongitude = endLon;

            // 경로 요청 (출발/도착 좌표 직접 지정)
            navController.RequestWalkingRoute(startLat, startLon, endLat, endLon);

            SendToFlutter("route_requested", $"{startLat},{startLon} -> {endLat},{endLon}");
        }
        catch (System.Exception e)
        {
            Debug.LogError($"[FlutterBridge] JSON 파싱 오류: {e.Message}");
            SendToFlutter("error", e.Message);
        }
    }

    /// <summary>
    /// Flutter에서 경로 초기화 명령을 수신합니다.
    /// </summary>
    public void ClearRoute(string _)
    {
        Debug.Log("[FlutterBridge] 경로 초기화 요청");

        if (navController != null)
        {
            navController.ClearRoute();
            SendToFlutter("route_cleared", "ok");
        }
    }

    /// <summary>
    /// Unity → Flutter로 메시지를 전송합니다.
    /// flutter_unity_widget의 onUnityMessage 콜백으로 수신됩니다.
    /// </summary>
    private void SendToFlutter(string type, string message)
    {
        string json = $"{{\"type\":\"{type}\",\"message\":\"{message}\"}}";
        Debug.Log($"[FlutterBridge] Flutter로 전송: {json}");

        // flutter_unity_widget은 UnityPlayer.UnitySendMessage 대신
        // Unity → Flutter 방향은 UnityMessageManager를 사용
        // 아래는 flutter_unity_widget 패키지가 제공하는 방식
        try
        {
            UnityMessageManager.Instance.SendMessageToFlutter(json);
        }
        catch (System.Exception e)
        {
            Debug.LogWarning($"[FlutterBridge] Flutter 전송 실패 (위젯 미연결): {e.Message}");
        }
    }
}
