using System;
using System.Collections;
using System.Collections.Generic;
using UnityEngine;
using Google.XR.ARCoreExtensions;
using UnityEngine.XR.ARFoundation;
using UnityEngine.Networking;
using System.Text.RegularExpressions;

public class ARPathAutoRenderer : MonoBehaviour
{

    [Header("AR Component")]
    public ARAnchorManager anchorManager;
    public AREarthManager earthManager; // VPS 관리

    [Header("Prefab")]
    public GameObject waypointPrefab;

    [Header("Accuracy Threshold")]
    public float horizontalAccuracyThreshold = 10f; // 수평 오차 허용 최대 (m)
    public float verticalAccuracyThreshold=5f; // 수직 오차 허용 최대 (m)

    [Header("Backend Config")]
    public string serverIp = "j14m102.p.ssafy.io";

    // CreateAnchors(), ClearAnchors 가 매 프레임마다 호출되는지 확인하기 위한 변수. 서비스 만들어지면 삭제.
    private int _createCallCount = 0;
    private int _clearCallCount = 0;

    // 내부 상태 관리
    private enum NavState
    {
        
        Initializing, // VPS 초기화
        WaitingAccuracy, // 정확도
        Ready, // 앵커 생성 준비 완료
        Creating, // 앵커 생성 중
        Done, // 완료
        Error // 에러

    }

    private NavState _state = NavState.Initializing;
    private string _eventHistory = "";
    private string _debugLog = "Initializing...";

    // 생성된 Object 관리 (Memory Leak)
    private List<GameObject> _spawnedObjects = new List<GameObject>();
    private List<ARGeospatialAnchor> _anchors = new List<ARGeospatialAnchor>();

    // 활성 코루틴 추적
    private List<Coroutine> _activeCoroutines = new List<Coroutine>();

    // 경로 라인 렌더리
    private LineRenderer _lineRenderer;

    // 테스트용 더미 데이터 (TODO: Backend API로 교체)
    private List<Waypoint> _waypoints = new List<Waypoint>()
    {

        new Waypoint
        {
            
            name = "Multicampus Main door",
            // y = 37.501371,
            // x = 127.039442,
            // y = 37.501524,
            // x = 127.039378, 
            // y = 37.501553, 
            // x = 127.039463, 
            // x = 37.501553, // x 를 '위도' 로, y 를 '경도' 로 바꿈
            // y = 127.039463, 
            // y = 37.597243,
            // x = 126.918257,
            // Multicampus 바로 앞 도로 스트리트뷰 파란선 바로 위
            x = 37.501541, 
            y = 127.039423, 
            altitudeOffset = 2f,
            type = WaypointType.Walk,
            instruction = "Pass the Main door"

        }
        // new Waypoint
        // {
            
        //     name = "Multicampus Lobby",
        //     // y = 37.501401,
        //     // x = 127.039541,
        //     // y = 37.501507,
        //     // x = 127.039320, 
        //     // y = 37.501511, 
        //     // x = 127.039352, 
        //     x = 37.501511, // x 를 '위도' 로, y 를 '경도' 로 바꿈
        //     y = 127.039352, 
        //     // y = 37.597208, 
        //     // x = 126.918348, 
        //     altitudeOffset = 2f,
        //     type = WaypointType.Walk,
        //     instruction = "Arrive the Lobby"

        // }

    };

    /*
        초기화
    */

    void InitLineRenderer()
    {

        // LineRenderer 초기화
        _lineRenderer = gameObject.AddComponent<LineRenderer>();
        _lineRenderer.startWidth = 0.1f;
        _lineRenderer.endWidth = 0.1f;
        _lineRenderer.material = new Material(Shader.Find("Sprites/Default"));
        _lineRenderer.startColor = Color.blue;
        _lineRenderer.endColor = Color.cyan;
        _lineRenderer.enabled = false; // 앵커 생성 완료 후 활성화

    }

    void Start()
    {

        InitLineRenderer();
        // StartCoroutine(GetRouteSequence(127.039442, 37.501371, 127.037242, 37.500482));

    }

    /*
    서버 통신 시퀀스 (전체 경로 -> 도보 상세 경로)
    */

    IEnumerator GetRouteSequence(double sx, double sy, double ex, double ey)
    {
        // _debugLog = "Fetching route from server...";
        _debugLog = "1. Start Coroutine";
        string detailUrl = $"http://{serverIp}/api/route/detail?sx={sx}&sy={sy}&ex={ex}&ey={ey}";

        using (UnityWebRequest request = UnityWebRequest.Get(detailUrl))
        {
            request.timeout = 5;
            _debugLog = "2. Sending Request...";

            yield return request.SendWebRequest();

            if (request.result != UnityWebRequest.Result.Success)
            {
                // _debugLog = $"Server Error: {request.error}";
                _debugLog = $"3. Fail: {request.error}";
                yield break;
            }

            string rawJson = request.downloadHandler.text;
            // _debugLog = $"[Summary Success]\nRaw Data: {rawJson.Substring(0, Mathf.Min(rawJson.Length, 100))}...";
            _debugLog = $"3. Success! Data: {request.downloadHandler.text.Substring(0, 20)}";

            // 전체 경로 요약 파싱
            RouteDetailResponse response = JsonUtility.FromJson<RouteDetailResponse>(request.downloadHandler.text);
            _waypoints.Clear();

            foreach (var segment in response.segments)
            {
                if (segment.traffic_type == 3) // 도보(Walk) 구간일 때
                {
                    // 도보 상세 좌표(GeoJSON)를 한 번 더 요청해서 가져옴
                    yield return StartCoroutine(FetchWalkingDetailedPath(segment));
                }
                else // 지하철/버스 구간일 때
                {
                    // segment.stations에 이미 들어있는 역 좌표들을 Waypoint로 변환
                    foreach (var s in segment.stations)
                    {
                        _waypoints.Add(new Waypoint { x = s.x, y = s.y, name = s.name, type = WaypointType.Subway });
                    }
                }
            }
        }
    }

    /*
    도보 상세 좌표(GeoJSON) 추출기
    */

    IEnumerator FetchWalkingDetailedPath(SegmentDetail segment)
    {
        // string walkingUrl = $"http://{serverIp}/api/route/walking?sx={segment.start_x}&sy={segment.start_y}&ex={segment.end_x}&ey={segment.end_y}";
        string walkingUrl = $"http://{serverIp}/api/route/walking?sx=127.039442&sy=37.501371&ex=127.037242&ey=37.500482";
        
        using (UnityWebRequest request = UnityWebRequest.Get(walkingUrl))
        {
            yield return request.SendWebRequest();

            if (request.result == UnityWebRequest.Result.Success)
            {
                // GeoJSON의 깊은 구조를 정규식으로 간단하게 좌표만 쏙 뽑아냅니다.
                // 형식: [127.1234, 37.5678] 패턴을 찾음
                string rawWalkingJson = request.downloadHandler.text;
                _debugLog = $"[Walk Success]\nRaw JSON: {rawWalkingJson.Substring(0, Mathf.Min(rawWalkingJson.Length, 150))}...";

                MatchCollection matches = Regex.Matches(rawWalkingJson, @"\[(\d+\.\d+),\s*(\d+\.\d+)\]");
                foreach (Match match in matches)
                {                    
                    _waypoints.Add(new Waypoint { 
                        x = double.Parse(match.Groups[1].Value), 
                        y = double.Parse(match.Groups[2].Value), 
                        name = "Walk Point", 
                        type = WaypointType.Walk,
                        altitudeOffset = 1.5f // 도보는 구슬을 조금 낮게 배치
                    });
                }
            }
            else
            {
                _debugLog = $"[Walk Fail] {request.error}";
            }
        }
    }

    /*
        메인 루프 VPS 상태 체크
    */

    void Update()
    {
        // if (Input.touchCount > 0 && Input.GetTouch(0).phase == TouchPhase.Began)
        // {
        //     _debugLog = "Force Restarting AR Session...";
        //     StartCoroutine(ResetARSession());
        // }

        // 이미 완료되었거나 오류
        if(_state==NavState.Done || _state == NavState.Error) return;
        // 앵커 생성 중 대기
        if(_state == NavState.Creating) return;

        // EarthState 확인
        // Enable -> VPS 준비 완료
        // 1. VPS 초기화 상태 체크
        if(earthManager.EarthState != EarthState.Enabled)
        {
            
            _state = NavState.Initializing;
            _debugLog = $"VPS Initializing...\n" +
                    $"EarthState: {earthManager.EarthState}\n" +
                    $"ARSession State: {ARSession.state}";
            return;

        }

        // var earthTrackingState = earthManager.EarthTrackingState;
        // if (earthTrackingState != TrackingState.Tracking)
        // {
        //     _state = NavState.Initializing;
        //     _debugLog = $"Searching for location... (Move your phone)\nState: {earthTrackingState}";
        //     return;
        // }

        // 정확도 확인
        // HorizontalAccuracy가 임계값보다 크면 아직 정밀도 부족
        // 2. 포즈 정보 가져오기
        var pose = earthManager.CameraGeospatialPose;

        if (pose.HorizontalAccuracy <= 0) 
        {
            _state = NavState.WaitingAccuracy;
            _debugLog = $"[VPS Tracking]\n" + 
                        $"Waiting for first GPS fix...\n" +
                        $"(Keep moving your phone)\n" + 
                        $"pose: {pose.VerticalAccuracy}\n" + 
                        $"{pose.HorizontalAccuracy}";
            return;
        }

        // 3. 실시간 정확도 로그 업데이트 (이게 보여야 현장에서 판단 가능)
        _state = NavState.WaitingAccuracy;
        _debugLog = $"[VPS Tracking]\n" + 
                    $"H-Acc: {pose.HorizontalAccuracy:F2}m (Target: {horizontalAccuracyThreshold}m)\n" +
                    $"V-Acc: {pose.VerticalAccuracy:F2}m\n" +
                    $"Lat/Lon: {pose.Latitude:F5}, {pose.Longitude:F5}";

        // 4. 정확도 충족 시 앵커 생성 시작
        if(pose.HorizontalAccuracy > horizontalAccuracyThreshold || pose.VerticalAccuracy > verticalAccuracyThreshold)
        {
            
            _state = NavState.WaitingAccuracy;
            _debugLog = $"Waiting Accuracy...\n" +
                        $"Horizontal Accuracy: {pose.HorizontalAccuracy:F1}m (Target: less than {horizontalAccuracyThreshold}m)\n" +
                        $"Vertical Accuracy: {pose.VerticalAccuracy:F1}m (Target: less than {verticalAccuracyThreshold}m)";
            
            return;

        }

        // 앵커 생성
        _state = NavState.Creating;
        _debugLog = $"Ready to VPS!\n" +
                    $"Horizontal Accuracy: {pose.HorizontalAccuracy:F1}m\n" +
                    $"Vertical Accuracy: {pose.OrientationYawAccuracy:F1}";
        
        CreateAnchors();

    }

    /*
        앵커 생성
    */

    void CreateAnchors()
    {
        
        // 기존 오브젝트 정리 후 재생성 (중복 방지)
        _createCallCount++;
        ClearAnchors();

        foreach (var waypoint in _waypoints)
        {
            
            var promise = anchorManager.ResolveAnchorOnTerrainAsync(
                
                waypoint.x,
                waypoint.y,
                waypoint.altitudeOffset,
                Quaternion.identity

            );

            // 코루틴 추적 리스트 추가
            var coroutine = StartCoroutine(WaitAndSpawn(promise, waypoint));
            _activeCoroutines.Add(coroutine);

        }

    }

    // 로그를 누적하는 헬퍼 함수 (기존 구조 유지하며 추가)
    private void AddLog(string msg)
    {
        string timestamp = DateTime.Now.ToString("HH:mm:ss");
        // 최신 로그가 위로 오게 함
        _eventHistory = $"[{timestamp}] {msg}\n" + _eventHistory;

        // 너무 길어지면 잘라내기 (최근 40줄만 유지)
        string[] lines = _eventHistory.Split('\n');
        if (lines.Length > 40)
        {
            // 40줄이 넘으면 0번부터 40번 줄까지만 다시 합침
            _eventHistory = string.Join("\n", lines, 0, 40);
        }
    }

    IEnumerator WaitAndSpawn(ResolveAnchorOnTerrainPromise promise, Waypoint waypoint)
    {
        float startTime = Time.time;
        AddLog($"Start resolving: {waypoint.name}");

        // yield return promise;
        // 비동기 작업이 완료될 때까지 루프를 돌며 상태 체크
        while (promise.State == PromiseState.Pending)
        {
            // float elapsed = Time.time - startTime;
            // _debugLog = $"[{waypoint.name}]\n" +
            //             $"Status: Step 2 Processing...\n" +
            //             $"Elapsed: {elapsed:F1}s\n" +
            //             $"Tracking: {earthManager.EarthTrackingState}\n" + 
            //             $"Geospatial Pose: {earthManager.CameraGeospatialPose.HorizontalAccuracy:F4}";

            // // 1분(60초) 넘어가면 사실상 무한 루프 가능성이 있으니 로그로 경고
            // if (elapsed > 60f) _debugLog = $"<color=red>[{waypoint.name}] Timeout!</color>";

            yield return null; // 다음 프레임까지 대기
        }

        var result = promise.Result;

        if (result.TerrainAnchorState == TerrainAnchorState.Success)
        {
            
            // 앵커 위치 프리팹 생성
            GameObject obj = Instantiate(waypointPrefab, result.Anchor.transform);
            obj.name = waypoint.name;

            // 오브젝트/앵커 관리 리스트 추가
            _spawnedObjects.Add(obj);
            _anchors.Add(result.Anchor);

            AddLog($"<color=green>SUCCESS:</color> {waypoint.name}");

            // 모든 앵커 생성 완료 시 라인 렌더링
            if(_spawnedObjects.Count == _waypoints.Count)
            {
                
                _state = NavState.Done;
                AddLog($"Done Create Path! ({_waypoints.Count} Point)");
                RenderPathLine();

            }

        }
        else
        {
            
            // // 실패 원인 로그
            // string debugInfo = $"[AR Debug] '{waypoint.name}' Fail\n" +
            //                    $"State: {result.TerrainAnchorState}\n" + 
            //                    $"Request Lat/Lon: x::{waypoint.x:F6}, y::{waypoint.y:F6}\n" + // 소수점 6 자리인지 확인.
            //                    // $"startState: {startState} -> endState: {endState}\n" + // 핸드폰(나)의 현재 위치 추적 상태 : Tracking(정상 추적 중), Initializing(초기화 중), None(추적 불가)
            //                    $"promise: {promise}\n" + 
            //                    $"result: {result}\n" + 
            //                    $"TerrainAnchorState: {result.TerrainAnchorState}\n" + // 특정 앵커의 생성 결과 상태 : Sucess(생성 성공), ErrorUnsupportedLocation(지원하지 않는 위치), ErrorNotAuthorized(권한 없음), TaskInProgress(계산 중)
            //                    $"waypointPrefab: {waypointPrefab}\n" + 
            //                    $"result.Anchor.transform: {result.Anchor.transform}\n" + 
            //                    $"Alt: {waypoint.altitudeOffset}\n" + 
            //                    $"_activeCoroutines: {_activeCoroutines}";
            // // result.Anchor가 생성은 되었지만 상태가 Success가 아닐 때 고도 체크
            // if (result.TerrainAnchorState == TerrainAnchorState.ErrorUnsupportedLocation)
            // {
            //     debugInfo += "→ Hint: This coordinate is outside Google's VPS map.";
            // }
            // Debug.LogWarning(debugInfo);
            _state = NavState.Error;
            AddLog($"<color=red>FAIL:</color> {waypoint.name} | {result.TerrainAnchorState}");
            /*
            구체적인 실패 가이드는 OnGUI 에서 보거나 로그 하단에 한 번만 출력
            */

        }

    }

    // IEnumerator ResetARSession()
    // {
    //     ARSession arSession = FindObjectOfType<ARSession>();
    //     if (arSession != null)
    //     {
    //         arSession.enabled = false;
    //         yield return new WaitForSeconds(1.0f);
    //         arSession.enabled = true;
    //         _debugLog = "AR Session Restarted.";
    //     }
    // }

    /*
        경로 라인 렌더링
    */

    void RenderPathLine()
    {
        
        if(_spawnedObjects.Count < 2) return;

        _lineRenderer.enabled = true;
        _lineRenderer.positionCount = _spawnedObjects.Count;

        for(int i = 0; i < _spawnedObjects.Count; i++)
        {
            
            _lineRenderer.SetPosition(i, _spawnedObjects[i].transform.position);

        }

    }

    // 정리

    void ClearAnchors()
    {
        _clearCallCount++;
        // 코루틴 중지
        foreach (var coroutine in _activeCoroutines)
        {
            
            if(coroutine != null) StopCoroutine(coroutine);

        }   
        _activeCoroutines.Clear();

        // 생성된 오브젝트 삭제
        foreach(var obj in _spawnedObjects)
        {
            
            if(obj != null) Destroy(obj);

        }
        _spawnedObjects.Clear();
        _anchors.Clear();

        // 라인 초기화
        _lineRenderer.enabled = false;
        _lineRenderer.positionCount = 0;

    }

    // 씬 종료 시 자동 정리
    void OnDestroy()
    {
        
        ClearAnchors();

    }

    /*
        실패 원인 안내 텍스트
    */

    string GetAnchorFailureGuide(TerrainAnchorState state)
    {
        return state switch
        {
            TerrainAnchorState.ErrorNotAuthorized =>
                "→ Check Google Cloud API KEY\n  Check Whether Activate ARCore API ",

            TerrainAnchorState.ErrorUnsupportedLocation =>
                "→ Current location is not supported VPS \n  Need to check Google VPS Coverage",

            TerrainAnchorState.ErrorInternal =>
                "→ Error in Google Server \n  Try it later",

            _ => $"→ Unknown: {state}"
        };
    }

    /*
        디버그 UI
    */
    void OnGUI()
    {
        GUI.matrix = Matrix4x4.Scale(Vector3.one * 2.5f);

        // 1. 실시간 VPS 포즈 정보 (상단 고정)
        var pose = earthManager.CameraGeospatialPose;
        string realTimeStatus = "<color=cyan><b>[Real-time VPS Status]</b></color>\n";
        if (earthManager.EarthState == EarthState.Enabled)
        {
            realTimeStatus += $"H-Acc: {pose.HorizontalAccuracy:F2}m / V-Acc: {pose.VerticalAccuracy:F2}m\n";
            realTimeStatus += $"Lat/Lon: {pose.Latitude:F5}, {pose.Longitude:F5}\n";
            realTimeStatus += $"State: {_state}\n"; // 현재 NavState 표시
        }
        else
        {
            realTimeStatus += $"EarthState: {earthManager.EarthState} (Initializing...)\n";
        }

        // 2. 누적된 이벤트 로그 출력 (실시간 상태 아래에 배치)
        string logDisplay = $"\n<color=yellow><b>[Event History]</b></color>\n{_eventHistory}";

        // Rect 좌표를 넉넉하게 잡아서 겹치지 않게 합니다.
        GUI.Label(new Rect(10, 10, 1000, 1000), $"{realTimeStatus}{logDisplay}");

        // 3. 데이터 무결성 체크 (화면 하단부로 이동)
        GUI.color = Color.yellow;
        string dataCheck = "<b>[Data Integrity Check]</b>\n";
        if (_waypoints != null && _waypoints.Count > 0)
        {
            var target = _waypoints[0];
            dataCheck += $"Target: {target.name} | {target.x:F7}, {target.y:F7}\n";
            bool isValid = (target.x != 0 && target.y != 0);
            dataCheck += $"Status: {(isValid ? "<color=green>VALID</color>" : "<color=red>ZERO_DATA</color>")}";
        }
        GUI.Label(new Rect(10, 450, 600, 100), dataCheck);

        // 4. 프레임 정보 (우측 하단 혹은 최하단)
        GUI.color = Color.cyan;
        string frameInfo = $"Frame: {Time.frameCount} | Create: {_createCallCount} | Clear: {_clearCallCount}";
        GUI.Label(new Rect(10, 550, 600, 50), frameInfo);
        
        GUI.color = Color.white;
    }

}
