using UnityEngine;
using UnityEngine.UI; // UI 사용을 위해 필수
using UnityEngine.XR.ARFoundation;
using UnityEngine.XR.ARSubsystems;
using Google.XR.ARCoreExtensions;

public class ARStatusUpdater : MonoBehaviour
{
    public AREarthManager earthManager;
    public Text statusText; // 방금 만든 StatusText를 여기에 드래그

    private float _timer = 0f;

    void Start()
    {
        // 앱이 켜지자마자 텍스트를 바꿉니다. 
        // 만약 빌드 후에도 "Waiting..."이라면 이 스크립트 자체가 안 돌아가는 겁니다.
        if(statusText != null) statusText.text = "Script Started. Searching Manager...";
    }

    void Update()
    {
        if (statusText == null) return;
    
        // 매 프레임 실행 확인용 (초 단위 표시)
        // 이 숫자가 올라가면 일단 앱은 살아있는 겁니다.
        string timeStamp = Time.time.ToString("F1");
        
        if (earthManager == null) {
            statusText.text = $"[{timeStamp}] Error: EarthManager is Null!";
            return;
        }

        // 성능 최적화: 0.5초마다 한 번만 텍스트 갱신 (가비지 최소화)
        _timer += Time.deltaTime;
        if (_timer < 0.5f) return;
        _timer = 0f;

        var trackingState = earthManager.EarthTrackingState;

        if (trackingState == TrackingState.Tracking)
        {
            double hAcc = earthManager.CameraGeospatialPose.HorizontalAccuracy;
            statusText.color = hAcc < 10.0 ? Color.green : Color.yellow;
            
            statusText.text = $"Status: VPS Tracking\nH-Acc: {hAcc:F2}m\n" + 
                             (hAcc > 10.0 ? "Searching for better accuracy..." : "Ready to go!");
        }
        else
        {
            statusText.color = Color.red;
            statusText.text = $"Status: Initializing...\nState: {trackingState}\nScan surroundings slowly";
        }
    }
}