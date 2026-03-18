using System.Collections;
using System.Collections.Generic;
using UnityEngine;
using Google.XR.ARCoreExtensions;
using UnityEngine.XR.ARFoundation;

public class ARPathAutoRenderer : MonoBehaviour
{
    public ARAnchorManager anchorManager; // 하이어라키의 XR Origin 연결
    public GameObject waypointPrefab;     // 아까 만든 Sphere 프리팹 연결
    private string debugLog = "로그 대기 중...";

    // 테스트용 더미 데이터 (나중에 Tmap/Flutter 데이터로 바뀔 부분)
    private List<Waypoint> dummyWaypoints = new List<Waypoint>()
    {
        new Waypoint { name = "멀캠 정문", latitude = 37.501371, longitude = 127.039442 },
        new Waypoint { name = "멀캠 로비", latitude = 37.501401, longitude = 127.039541 }
    };

    void Start()
    {
        // 앱 시작 5초 후 자동 생성 시작 (VPS 안정화 대기)
        Invoke("CreateAnchors", 5.0f);
    }

    void CreateAnchors()
    {
        foreach (var point in dummyWaypoints)
        {
            // [핵심] 코드로 지면 앵커 요청하기
            // (위도, 경도, 고도오프셋0, 회전값)
            var promise = anchorManager.ResolveAnchorOnTerrainAsync(
                point.latitude, point.longitude, 2, Quaternion.identity);

            // 서버 응답을 기다리는 코루틴 실행
            StartCoroutine(WaitAndSpawn(promise, point.name));
        }
    }

    IEnumerator WaitAndSpawn(ResolveAnchorOnTerrainPromise promise, string pName)
    {
        yield return promise; // 서버 응답 대기

        var result = promise.Result;
        debugLog = $"{pName} 상태: {result.TerrainAnchorState}";
        if (result.TerrainAnchorState == TerrainAnchorState.Success)
        {
            // 성공하면 서버가 잡아준 위치(result.Anchor)에 프리팹 생성!
            GameObject obj = Instantiate(waypointPrefab, result.Anchor.transform);
            Debug.Log($"{pName} 생성 완료!");
        }
        else
        {
            Debug.LogWarning($"{pName} 생성 실패: {result.TerrainAnchorState}");
        }
    }

    void OnGUI() 
    {
        GUI.matrix = Matrix4x4.Scale(Vector3.one * 3); // 글자 크게
        GUI.Label(new Rect(10, 10, 500, 100), debugLog);
    }
}