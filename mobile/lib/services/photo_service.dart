import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'api_client.dart';

class PreparedEvidencePhoto {
  const PreparedEvidencePhoto({
    required this.bytes,
    required this.sizeKb,
    required this.fileName,
  });

  final Uint8List bytes;
  final int sizeKb;
  final String fileName;
}

/// Mengambil foto bukti selisih, mengompres di perangkat (~200-500 KB),
/// dan mengunggah langsung ke Supabase Storage via Signed Upload URL.
class PhotoService {
  PhotoService({ImagePicker? picker}) : _picker = picker ?? ImagePicker();

  final ImagePicker _picker;

  Future<PreparedEvidencePhoto?> pickAndCompress({
    ImageSource source = ImageSource.camera,
  }) async {
    final picked = await _picker.pickImage(
      source: source,
      maxWidth: 1600,
      maxHeight: 1600,
    );
    if (picked == null) return null;

    final rawBytes = await File(picked.path).readAsBytes();
    int quality = 75;
    Uint8List compressed = await FlutterImageCompress.compressWithList(
      rawBytes,
      minWidth: 1280,
      minHeight: 1280,
      quality: quality,
      format: CompressFormat.jpeg,
    );

    // Turunkan kualitas bila masih di atas ~480 KB
    while (compressed.lengthInBytes > 480 * 1024 && quality > 35) {
      quality -= 15;
      compressed = await FlutterImageCompress.compressWithList(
        rawBytes,
        minWidth: 1024,
        minHeight: 1024,
        quality: quality,
        format: CompressFormat.jpeg,
      );
    }

    return PreparedEvidencePhoto(
      bytes: compressed,
      sizeKb: (compressed.lengthInBytes / 1024).round(),
      fileName: picked.name,
    );
  }

  /// Upload langsung ke Signed Upload URL (tidak melewati body Vercel).
  Future<String> uploadEvidence({
    required ApiClient api,
    required String batchId,
    required String stage,
    required PreparedEvidencePhoto photo,
  }) async {
    final signed = await api.requestUploadUrl(
      batchId: batchId,
      stage: stage,
      contentType: 'image/jpeg',
      fileSizeBytes: photo.bytes.lengthInBytes,
    );

    final putRes = await http
        .put(
          Uri.parse(signed.signedUploadUrl),
          headers: {'Content-Type': 'image/jpeg'},
          body: photo.bytes,
        )
        .timeout(const Duration(seconds: 30));

    if (putRes.statusCode < 200 || putRes.statusCode >= 300) {
      throw ApiException(
        code: 'UPLOAD_FAILED',
        message:
            'Gagal mengunggah foto bukti (${putRes.statusCode}). Coba lagi.',
        statusCode: putRes.statusCode,
      );
    }
    return signed.objectPath;
  }

  /// Upload foto katalog barang (opsional) via Signed Upload URL.
  Future<String> uploadItemPhoto({
    required ApiClient api,
    required PreparedEvidencePhoto photo,
  }) async {
    final signed = await api.requestItemUploadUrl(
      contentType: 'image/jpeg',
      fileSizeBytes: photo.bytes.lengthInBytes,
    );

    final putRes = await http
        .put(
          Uri.parse(signed.signedUploadUrl),
          headers: {'Content-Type': 'image/jpeg'},
          body: photo.bytes,
        )
        .timeout(const Duration(seconds: 30));

    if (putRes.statusCode < 200 || putRes.statusCode >= 300) {
      throw ApiException(
        code: 'UPLOAD_FAILED',
        message: 'Gagal mengunggah foto barang (${putRes.statusCode}).',
        statusCode: putRes.statusCode,
      );
    }
    return signed.objectPath;
  }

  /// Upload foto bukti v2.0 (`qc-evidence` | `sj-revision` | `fg-part`) via Signed Upload URL.
  Future<String> uploadV2Photo({
    required ApiClient api,
    required String category,
    required PreparedEvidencePhoto photo,
  }) async {
    final signed = await api.requestV2UploadUrl(
      category: category,
      contentType: 'image/jpeg',
      fileSizeBytes: photo.bytes.lengthInBytes,
    );

    final putRes = await http
        .put(
          Uri.parse(signed.signedUploadUrl),
          headers: {'Content-Type': 'image/jpeg'},
          body: photo.bytes,
        )
        .timeout(const Duration(seconds: 30));

    if (putRes.statusCode < 200 || putRes.statusCode >= 300) {
      throw ApiException(
        code: 'UPLOAD_FAILED',
        message: 'Gagal mengunggah foto (${putRes.statusCode}). Coba lagi.',
        statusCode: putRes.statusCode,
      );
    }
    return signed.objectPath;
  }
}
