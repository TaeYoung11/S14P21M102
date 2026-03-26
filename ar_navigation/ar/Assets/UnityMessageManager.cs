using System;
using System.Collections.Generic;
using UnityEngine;

/// <summary>
/// flutter_unity_widget 연동용 메시지 매니저.
/// Unity → Flutter 방향 메시지 전송을 담당합니다.
///
/// flutter_unity_widget 패키지가 Android/iOS 네이티브 레이어에서
/// 이 클래스의 SendMessageToFlutter()를 후킹하여 Flutter 측으로 전달합니다.
/// </summary>
public class UnityMessageManager : MonoBehaviour
{
    private static UnityMessageManager _instance;
    public static UnityMessageManager Instance
    {
        get
        {
            if (_instance == null)
            {
                GameObject go = GameObject.Find("UnityMessageManager");
                if (go == null)
                {
                    go = new GameObject("UnityMessageManager");
                    DontDestroyOnLoad(go);
                }
                _instance = go.GetComponent<UnityMessageManager>();
                if (_instance == null)
                    _instance = go.AddComponent<UnityMessageManager>();
            }
            return _instance;
        }
    }

    public event Action<string> OnFlutterMessage;

    void Awake()
    {
        if (_instance == null)
        {
            _instance = this;
            DontDestroyOnLoad(gameObject);
        }
        else if (_instance != this)
        {
            Destroy(gameObject);
        }
    }

    /// <summary>
    /// Flutter → Unity 메시지 수신 (flutter_unity_widget 네이티브 레이어가 호출)
    /// </summary>
    public void onMessage(string message)
    {
        Debug.Log($"[UnityMessageManager] Flutter에서 수신: {message}");
        OnFlutterMessage?.Invoke(message);
    }

    /// <summary>
    /// Unity → Flutter 메시지 전송.
    /// flutter_unity_widget이 이 메서드를 네이티브 브릿지로 후킹합니다.
    /// </summary>
    public void SendMessageToFlutter(string message)
    {
        Debug.Log($"[UnityMessageManager] Flutter로 전송: {message}");
        // flutter_unity_widget 네이티브 플러그인이 이 호출을 인터셉트하여
        // Flutter의 onUnityMessage 콜백으로 전달합니다.
        // 독립 실행 시에는 로그만 출력됩니다.
    }
}
