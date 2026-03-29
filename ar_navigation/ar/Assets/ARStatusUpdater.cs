using UnityEngine;
using UnityEngine.UI;
using UnityEngine.XR.ARFoundation;
using UnityEngine.XR.ARSubsystems;
using Google.XR.ARCoreExtensions;
using Google.XR.ARCoreExtensions.GeospatialCreator;

public class ARStatusUpdater : MonoBehaviour
{
    public AREarthManager earthManager;
    public ARSession arSession;
    public ARAnchorManager anchorManager;
    public Text statusText;

    private float _timer = 0f;
    private ARGeospatialCreatorAnchor[] _creatorAnchors;

    // 테스트 앵커 진단용
    private bool _testStarted = false;
    private string _testResult = "테스트 대기";
    private bool _testDone = false;

    void Start()
    {
        if (statusText != null)
            statusText.text = "Script Started...";

        if (earthManager == null)
            earthManager = FindObjectOfType<AREarthManager>();
        if (arSession == null)
            arSession = FindObjectOfType<ARSession>();
        if (anchorManager == null)
            anchorManager = FindObjectOfType<ARAnchorManager>();

        _creatorAnchors = FindObjectsOfType<ARGeospatialCreatorAnchor>();
    }

    void Update()
    {
        if (statusText == null) return;

        _timer += Time.deltaTime;
        if (_timer < 0.5f) return;
        _timer = 0f;

        string t = Time.time.ToString("F1");
        var sessionState = ARSession.state;

        if (sessionState != ARSessionState.SessionTracking)
        {
            statusText.color = Color.red;
            statusText.text = $"[{t}] AR Session: {sessionState}";
            return;
        }

        if (earthManager == null)
        {
            statusText.color = Color.red;
            statusText.text = $"[{t}] EarthManager: Null!";
            return;
        }

        var earthState = earthManager.EarthState;
        if (earthState != EarthState.Enabled)
        {
            statusText.color = Color.red;
            statusText.text = $"[{t}] EarthState: {earthState}";
            return;
        }

        var tracking = earthManager.EarthTrackingState;

        // VPS Tracking 되면 테스트 앵커 1개 생성 시도
        if (tracking == TrackingState.Tracking && !_testStarted)
        {
            _testStarted = true;
            TryCreateTestAnchor();
        }

        string anchorInfo = GetAnchorStatus();

        if (tracking == TrackingState.Tracking)
        {
            var pose = earthManager.CameraGeospatialPose;
            statusText.color = Color.green;
            statusText.text = $"[{t}] VPS OK H:{pose.HorizontalAccuracy:F1}m\n" +
                              $"AnchorMgr: {(anchorManager != null ? anchorManager.gameObject.name : "NULL")}\n" +
                              $"테스트앵커: {_testResult}\n" +
                              $"{anchorInfo}";
        }
        else
        {
            statusText.color = Color.red;
            statusText.text = $"[{t}] Tracking: {tracking}\n" +
                              $"Location: {Input.location.status}\n" +
                              $"{anchorInfo}";
        }
    }

    void TryCreateTestAnchor()
    {
        // 1. ARAnchorManager 확인
        if (anchorManager == null)
        {
            _testResult = "FAIL: AnchorManager NULL";
            _testDone = true;
            return;
        }

        if (!anchorManager.enabled)
        {
            _testResult = "FAIL: AnchorManager disabled";
            _testDone = true;
            return;
        }

        // 2. 현재 카메라 위치에 WGS84 앵커 시도 (가장 단순한 방식)
        var pose = earthManager.CameraGeospatialPose;
        _testResult = $"생성 중... lat:{pose.Latitude:F4}";

        try
        {
            // 먼저 가장 단순한 WGS84 앵커 시도
            ARGeospatialAnchor wgs84Anchor = anchorManager.AddAnchor(
                pose.Latitude, pose.Longitude, pose.Altitude, Quaternion.identity);

            if (wgs84Anchor != null)
            {
                _testResult = $"WGS84 OK! | Terrain 테스트 중...";
                // WGS84 성공 → Terrain도 시도
                StartCoroutine(TryTerrainAnchor(pose.Latitude, pose.Longitude));
            }
            else
            {
                _testResult = "FAIL: WGS84 AddAnchor returned null";
                _testDone = true;
            }
        }
        catch (System.Exception e)
        {
            _testResult = $"FAIL: {e.GetType().Name}: {e.Message}";
            _testDone = true;
        }
    }

    System.Collections.IEnumerator TryTerrainAnchor(double lat, double lon)
    {
        ResolveAnchorOnTerrainPromise promise = null;
        try
        {
            promise = anchorManager.ResolveAnchorOnTerrainAsync(
                lat, lon, 1.5, Quaternion.identity);
        }
        catch (System.Exception e)
        {
            _testResult = $"WGS84 OK | Terrain FAIL: {e.GetType().Name}";
            _testDone = true;
            yield break;
        }

        yield return promise;

        var result = promise.Result;
        if (result.TerrainAnchorState == TerrainAnchorState.Success)
        {
            _testResult = $"WGS84 OK | Terrain OK!";
        }
        else
        {
            _testResult = $"WGS84 OK | Terrain FAIL: {result.TerrainAnchorState}";
        }
        _testDone = true;
    }

    string GetAnchorStatus()
    {
        if (_creatorAnchors == null || _creatorAnchors.Length == 0)
            return "CreatorAnchors: 0개";

        int total = _creatorAnchors.Length;
        int resolved = 0;
        int waiting = 0;

        for (int i = 0; i < _creatorAnchors.Length; i++)
        {
            var anchor = _creatorAnchors[i];
            if (anchor == null) continue;

            var parentAnchor = anchor.GetComponentInParent<ARGeospatialAnchor>();
            if (parentAnchor != null)
                resolved++;
            else
                waiting++;
        }

        return $"Creator: {total}개 성공:{resolved} 대기:{waiting}";
    }
}
