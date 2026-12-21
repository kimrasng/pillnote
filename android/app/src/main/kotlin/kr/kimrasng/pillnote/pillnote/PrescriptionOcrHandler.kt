package kr.kimrasng.pillnote.pillnote

import android.content.Context
import android.net.Uri
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.text.TextRecognition
import com.google.mlkit.vision.text.korean.KoreanTextRecognizerOptions
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMethodCodec
import java.io.File

object PrescriptionOcrHandler {
    fun register(context: Context, messenger: BinaryMessenger) {
        val queue = messenger.makeBackgroundTaskQueue()
        MethodChannel(messenger, "pillnote/prescription_ocr", StandardMethodCodec.INSTANCE, queue)
            .setMethodCallHandler { call, result ->
                val path = call.argument<String>("path")
                when {
                    call.method != "recognizeText" -> result.notImplemented()
                    path.isNullOrBlank() -> result.error("INVALID_IMAGE", "사진을 열지 못했어요.", null)
                    else -> recognize(context, path, result)
                }
            }
    }

    private fun recognize(context: Context, path: String, result: MethodChannel.Result) {
        val image = try {
            InputImage.fromFilePath(context, Uri.fromFile(File(path)))
        } catch (_: Exception) {
            result.error("INVALID_IMAGE", "사진을 열지 못했어요.", null)
            return
        }
        // fromFilePath applies EXIF to the bitmap. Account for any remaining rotation.
        val rotated = image.rotationDegrees == 90 || image.rotationDegrees == 270
        val width = (if (rotated) image.height else image.width).toDouble()
        val height = (if (rotated) image.width else image.height).toDouble()
        val recognizer = TextRecognition.getClient(KoreanTextRecognizerOptions.Builder().build())
        recognizer.process(image)
            .addOnSuccessListener { text ->
                result.success(text.textBlocks.flatMap { block ->
                    block.lines.mapNotNull { line ->
                        val box = line.boundingBox ?: return@mapNotNull null
                        mapOf(
                            "text" to line.text,
                            "left" to (box.left / width).coerceIn(0.0, 1.0),
                            "top" to (box.top / height).coerceIn(0.0, 1.0),
                            "right" to (box.right / width).coerceIn(0.0, 1.0),
                            "bottom" to (box.bottom / height).coerceIn(0.0, 1.0)
                        )
                    }
                })
            }
            .addOnFailureListener { result.error("OCR_FAILED", "사진 속 글자를 읽지 못했어요.", null) }
            .addOnCanceledListener { result.error("OCR_FAILED", "사진 속 글자를 읽지 못했어요.", null) }
            .addOnCompleteListener { recognizer.close() }
    }
}
