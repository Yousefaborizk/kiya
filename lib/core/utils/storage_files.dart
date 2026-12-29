import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const _imageTypes = {
  'jpg': 'image/jpeg',
  'jpeg': 'image/jpeg',
  'png': 'image/png',
  'webp': 'image/webp',
  'gif': 'image/gif',
};

/// Lower-case extension of [name], or an empty string.
String extensionOf(String name) {
  final dot = name.lastIndexOf('.');
  return dot < 0 ? '' : name.substring(dot + 1).toLowerCase();
}

/// Stores a picture in a public bucket and returns its address. The name is
/// always new, so nobody keeps seeing an older picture from a cache.
Future<String> uploadPublicImage(
  String bucket,
  String folder,
  XFile file,
) async {
  final ext = extensionOf(file.name);
  final type = _imageTypes[ext] ?? file.mimeType ?? 'image/jpeg';
  final storage = Supabase.instance.client.storage.from(bucket);
  final path = '$folder/${DateTime.now().microsecondsSinceEpoch}'
      '.${_imageTypes.containsKey(ext) ? ext : type.split('/').last}';
  await storage.uploadBinary(path, await file.readAsBytes(),
      fileOptions: FileOptions(contentType: type));
  return storage.getPublicUrl(path);
}

/// Path inside [bucket] of a public address, or null for a foreign address.
String? publicPath(String bucket, String? url) {
  if (url == null) return null;
  final marker = '/object/public/$bucket/';
  final at = url.indexOf(marker);
  return at < 0 ? null : Uri.decodeFull(url.substring(at + marker.length));
}

/// Removes a stored picture. Failing leaves an unused file, which harms nobody.
Future<void> removePublicImage(String bucket, String? url) async {
  final path = publicPath(bucket, url);
  if (path == null) return;
  try {
    await Supabase.instance.client.storage.from(bucket).remove([path]);
  } catch (_) {}
}
