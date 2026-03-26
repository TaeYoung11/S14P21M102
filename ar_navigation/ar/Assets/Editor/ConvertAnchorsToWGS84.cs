using UnityEngine;
using UnityEditor;
using Google.XR.ARCoreExtensions.GeospatialCreator;

public class ConvertAnchorsToWGS84
{
    [MenuItem("Tools/Convert All Anchors to WGS84 (Altitude 82)")]
    static void ConvertAll()
    {
        var anchors = GameObject.FindObjectsOfType<ARGeospatialCreatorAnchor>();
        int count = 0;

        foreach (var anchor in anchors)
        {
            Undo.RecordObject(anchor, "Convert to WGS84");

            anchor.AltitudeType = AnchorAltitudeType.WGS84;
            anchor.Altitude = 82.0;

            EditorUtility.SetDirty(anchor);
            count++;
        }

        Debug.Log($"Converted {count} anchors to WGS84 with altitude 82m");
        EditorUtility.DisplayDialog("완료", $"{count}개 앵커를 WGS84 (고도 82m)로 변환했습니다.", "OK");
    }
}
