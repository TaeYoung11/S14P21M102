using System;
using System.Collections.Generic;

// 웨이포인트 타입 정의
public enum WaypointType
{
    Walk,
    Subway,
    Bus,
    Transfer,
    Indoor

}

[Serializable]
public class Waypoint 
{
    public string name;      // 지점 이름 (예: 정문, 로비)
    public double x;  // 위도
    public double y; // 경도
    public double altitude; // 고도
    public float altitudeOffset; // 지면에서 띄울 높이
    public WaypointType type; // 이동 수단
    public string instruction; // 안내 텍스트
    public string stationId; // 실내 진입 시 역사 ID
    public int floor; // 실내 층수

}

[Serializable]
public class RouteData
{
    
    public string routeId;
    public List<Waypoint> waypoints;

}

/* 
백엔드 API 응답을 받아내기 위한 클래스들
*/

[Serializable]
public class RouteDetailResponse // /api/route/detail 응답용
{
    public List<SegmentDetail> segments;
}

[Serializable]
public class SegmentDetail
{
    public int traffic_type; // 1:지하철, 2:버스, 3:도보
    public double start_x;   // 도보 시작점 경도
    public double start_y;   // 도보 시작점 위도
    public double end_x;     // 도보 도착점 경도
    public double end_y;     // 도보 도착점 위도
    public List<Waypoint> stations; // 지하철/버스일 때 들어오는 역 목록
}

[Serializable]
public class WalkingGeoJSON // /api/route/walking 응답용 (간략화)
{
    public List<Feature> features;
}

[Serializable]
public class Feature
{
    public Geometry geometry;
}

[Serializable]
public class Geometry
{
    public string type;
    public List<List<double>> coordinates; // [[127.1, 37.1], [127.2, 37.2] ...]
}