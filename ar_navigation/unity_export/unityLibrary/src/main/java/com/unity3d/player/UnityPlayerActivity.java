package com.unity3d.player;

import android.app.Activity;
import android.content.Intent;
import android.content.res.Configuration;
import android.graphics.PixelFormat;
import android.os.Bundle;
import android.view.KeyEvent;
import android.view.MotionEvent;
import android.view.View;
import android.view.Window;
import android.view.WindowManager;
import android.os.Process;

public class UnityPlayerActivity extends Activity implements IUnityPlayerLifecycleEvents
{
    protected UnityPlayer mUnityPlayer; // don't change the name of this variable; referenced from native code

    // Override this in your custom UnityPlayerActivity to tweak the command line arguments passed to the Unity Android Player
    // The command line arguments are passed as a string, separated by spaces
    // UnityPlayerActivity calls this from 'onCreate'
    // Supported: -force-gles20, -force-gles30, -force-gles31, -force-gles31aep, -force-gles32, -force-gles, -force-vulkan
    // See https://docs.unity3d.com/Manual/CommandLineArguments.html
    // @param cmdLine the current command line arguments, may be null
    // @return the modified command line string or null
    protected String updateUnityCommandLineArguments(String cmdLine)
    {
        return cmdLine;
    }

    // Flutter에서 전달받은 좌표 및 경로 (Intent extras)
    private double startLat, startLon, endLat, endLon;
    private String waypointsJson = "[]";
    private boolean hasCoordinates = false;

    // Setup activity layout
    @Override protected void onCreate(Bundle savedInstanceState)
    {
        requestWindowFeature(Window.FEATURE_NO_TITLE);
        super.onCreate(savedInstanceState);

        String cmdLine = updateUnityCommandLineArguments(getIntent().getStringExtra("unity"));
        getIntent().putExtra("unity", cmdLine);

        // Flutter에서 전달된 좌표를 Intent extras에서 읽기
        Bundle extras = getIntent().getExtras();
        if (extras != null) {
            startLat = extras.getDouble("startLat", 0.0);
            startLon = extras.getDouble("startLon", 0.0);
            endLat = extras.getDouble("endLat", 0.0);
            endLon = extras.getDouble("endLon", 0.0);
            waypointsJson = extras.getString("waypointsJson", "[]");
            hasCoordinates = (startLat != 0.0 || startLon != 0.0 || endLat != 0.0 || endLon != 0.0);
            android.util.Log.d("UnityPlayerActivity",
                "데이터 수신: start=(" + startLat + "," + startLon + ") end=(" + endLat + "," + endLon + ") points=" + waypointsJson);
        }

        mUnityPlayer = new UnityPlayer(this, this);
        setContentView(mUnityPlayer);
        mUnityPlayer.requestFocus();

        // Unity 초기화 완료 후 좌표를 FlutterBridge로 전달 (지연 전송)
        if (hasCoordinates) {
            mUnityPlayer.postDelayed(new Runnable() {
                @Override
                public void run() {
                    sendCoordinatesToUnity();
                }
            }, 1000); // Unity 씬 로딩 대기 (1초)
        }

        // 웜업 모드인 경우 즉시 백그라운드로 이동
        if (extras != null && extras.getBoolean("warmup", false)) {
            android.util.Log.d("UnityPlayerActivity", "Warm-up task being sent to background");
            moveTaskToBack(true);
        }
    }

    /**
     * Intent로 받은 좌표를 Unity의 FlutterBridge.ReceiveCoordinates()로 전달합니다.
     * UnitySendMessage는 메인 스레드에서 호출해야 합니다.
     */
    private void sendCoordinatesToUnity() {
        if (!hasCoordinates) return;

        String json = "{\"startLat\":" + startLat
                + ",\"startLon\":" + startLon
                + ",\"endLat\":" + endLat
                + ",\"endLon\":" + endLon
                + ",\"waypoints\":" + (waypointsJson != null ? waypointsJson : "[]") + "}";

        android.util.Log.d("UnityPlayerActivity", "Unity로 좌표 전송: " + json);

        try {
            // FlutterBridge GameObject의 ReceiveCoordinates 메서드 호출
            com.unity3d.player.UnityPlayer.UnitySendMessage(
                "FlutterBridge", "ReceiveCoordinates", json);
        } catch (Exception e) {
            android.util.Log.e("UnityPlayerActivity", "Unity 좌표 전송 실패: " + e.getMessage());
            // 1초 후 재시도 (씬 로딩이 아직 안 끝났을 수 있음)
            mUnityPlayer.postDelayed(new Runnable() {
                @Override
                public void run() {
                    try {
                        String retryJson = "{\"startLat\":" + startLat
                                + ",\"startLon\":" + startLon
                                + ",\"endLat\":" + endLat
                                + ",\"endLon\":" + endLon
                                + ",\"waypoints\":" + (waypointsJson != null ? waypointsJson : "[]") + "}";
                        com.unity3d.player.UnityPlayer.UnitySendMessage(
                            "FlutterBridge", "ReceiveCoordinates", retryJson);
                    } catch (Exception ex) {
                        android.util.Log.e("UnityPlayerActivity", "Unity 좌표 재전송 실패: " + ex.getMessage());
                    }
                }
            }, 2000);
        }
    }

    // When Unity player unloaded move task to background
    @Override public void onUnityPlayerUnloaded() {
        moveTaskToBack(true);
    }

    // Callback before Unity player process is killed
    @Override public void onUnityPlayerQuitted() {
    }

    @Override protected void onNewIntent(Intent intent)
    {
        // To support deep linking, we need to make sure that the client can get access to
        // the last sent intent. The clients access this through a JNI api that allows them
        // to get the intent set on launch. To update that after launch we have to manually
        // replace the intent with the one caught here.
        setIntent(intent);
        mUnityPlayer.newIntent(intent);

        // 새 인텐트에서 좌표 정보 다시 읽기
        Bundle extras = intent.getExtras();
        if (extras != null) {
            startLat = extras.getDouble("startLat", 0.0);
            startLon = extras.getDouble("startLon", 0.0);
            endLat = extras.getDouble("endLat", 0.0);
            endLon = extras.getDouble("endLon", 0.0);
            waypointsJson = extras.getString("waypointsJson", "[]");
            hasCoordinates = (startLat != 0.0 || startLon != 0.0 || endLat != 0.0 || endLon != 0.0);
            
            if (hasCoordinates) {
                android.util.Log.d("UnityPlayerActivity", "New coordinates received in onNewIntent, sending to Unity...");
                sendCoordinatesToUnity();
            }
        }
    }

    // Quit Unity
    @Override protected void onDestroy ()
    {
        mUnityPlayer.destroy();
        super.onDestroy();
    }

    // If the activity is in multi window mode or resizing the activity is allowed we will use
    // onStart/onStop (the visibility callbacks) to determine when to pause/resume.
    // Otherwise it will be done in onPause/onResume as Unity has done historically to preserve
    // existing behavior.
    @Override protected void onStop()
    {
        super.onStop();
        mUnityPlayer.onStop();
    }

    @Override protected void onStart()
    {
        super.onStart();
        mUnityPlayer.onStart();
    }

    // Pause Unity
    @Override protected void onPause()
    {
        super.onPause();
        mUnityPlayer.onPause();
    }

    // Resume Unity
    @Override protected void onResume()
    {
        super.onResume();
        mUnityPlayer.onResume();
    }

    // Low Memory Unity
    @Override public void onLowMemory()
    {
        super.onLowMemory();
        mUnityPlayer.lowMemory();
    }

    // Trim Memory Unity
    @Override public void onTrimMemory(int level)
    {
        super.onTrimMemory(level);
        if (level == TRIM_MEMORY_RUNNING_CRITICAL)
        {
            mUnityPlayer.lowMemory();
        }
    }

    // This ensures the layout will be correct.
    @Override public void onConfigurationChanged(Configuration newConfig)
    {
        super.onConfigurationChanged(newConfig);
        mUnityPlayer.configurationChanged(newConfig);
    }

    // Notify Unity of the focus change.
    @Override public void onWindowFocusChanged(boolean hasFocus)
    {
        super.onWindowFocusChanged(hasFocus);
        mUnityPlayer.windowFocusChanged(hasFocus);
    }

    // For some reason the multiple keyevent type is not supported by the ndk.
    // Force event injection by overriding dispatchKeyEvent().
    @Override public boolean dispatchKeyEvent(KeyEvent event)
    {
        if (event.getAction() == KeyEvent.ACTION_MULTIPLE)
            return mUnityPlayer.injectEvent(event);
        return super.dispatchKeyEvent(event);
    }

    // Pass any events not handled by (unfocused) views straight to UnityPlayer
    @Override public boolean onKeyUp(int keyCode, KeyEvent event)     { return mUnityPlayer.onKeyUp(keyCode, event); }
    @Override public boolean onKeyDown(int keyCode, KeyEvent event)   { return mUnityPlayer.onKeyDown(keyCode, event); }
    @Override public boolean onTouchEvent(MotionEvent event)          { return mUnityPlayer.onTouchEvent(event); }
    @Override public boolean onGenericMotionEvent(MotionEvent event)  { return mUnityPlayer.onGenericMotionEvent(event); }
}
