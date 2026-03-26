using UnityEngine;

public class SimplePathConnector : MonoBehaviour
{
    public LineRenderer lineRenderer;
    public Transform[] waypoints; // 하이어라키의 Sphere 4개를 여기에 넣을 거예요

    void Update()
    {
        // 앵커가 없거나 2개 미만이면 선을 그릴 수 없음
        if (waypoints == null || waypoints.Length < 2) return;

        // 1. 선의 점 개수를 앵커 개수와 맞춤
        lineRenderer.positionCount = waypoints.Length;

        // 2. 각 앵커의 현재 위치(고도 80m가 반영된 위치)를 선의 점으로 연결
        for (int i = 0; i < waypoints.Length; i++)
        {
            if (waypoints[i] != null)
            {
                lineRenderer.SetPosition(i, waypoints[i].position);
            }
        }
    }
}