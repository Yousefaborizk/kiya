import 'package:cached_network_image/cached_network_image.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../../core/access/app_access.dart';
import '../../../core/theme/app_theme.dart';
import '../../../providers/current_role_provider.dart';
import '../../../widgets/shared/page_parts.dart';
import '../models/product_image_model.dart';
import '../models/product_model.dart';
import '../providers/product_provider.dart';

final productImagesProvider = FutureProvider.autoDispose
    .family<List<ProductImageModel>, String>((ref, productId) =>
        ref.watch(productServiceProvider).getProductImages(productId));

/// The product's pictures. One of them is the main picture shown in lists.
class ProductImagesCard extends ConsumerStatefulWidget {
  final ProductModel product;
  const ProductImagesCard({super.key, required this.product});

  @override
  ConsumerState<ProductImagesCard> createState() => _ProductImagesCardState();
}

class _ProductImagesCardState extends ConsumerState<ProductImagesCard> {
  bool _busy = false;

  Future<void> _run(Future<void> Function() task) async {
    setState(() => _busy = true);
    try {
      await task();
    } catch (e) {
      if (mounted) showMessage(context, errorText(e), isError: true);
    } finally {
      // Refreshed after a failure too: some of the pictures may be saved.
      if (mounted) {
        ref.invalidate(productImagesProvider(widget.product.id));
        ref.invalidate(productByIdProvider(widget.product.id));
        ref.invalidate(productsListProvider);
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _add() async {
    final files =
        await ImagePicker().pickMultiImage(maxWidth: 1600, imageQuality: 82);
    if (files.isEmpty) return;
    await _run(() => ref
        .read(productServiceProvider)
        .uploadProductImages(widget.product, files));
  }

  Future<void> _delete(ProductImageModel image) async {
    final confirmed = await confirmAction(
      context,
      title: 'confirm_delete'.tr(),
      message: 'image_delete_confirm'.tr(),
      action: 'delete'.tr(),
    );
    if (!confirmed) return;
    await _run(() => ref
        .read(productServiceProvider)
        .removeProductImage(widget.product, image));
  }

  @override
  Widget build(BuildContext context) {
    final canEdit = ref.watch(canProvider(AppAction.editProducts));
    final images = ref.watch(productImagesProvider(widget.product.id));

    return SectionCard(
      title: 'product_images'.tr(),
      trailing: canEdit
          ? TextButton.icon(
              onPressed: _busy ? null : _add,
              icon: const Icon(Icons.add_photo_alternate_outlined, size: 18),
              label: Text((_busy ? 'uploading' : 'image_add').tr()),
            )
          : null,
      child: images.when(
        loading: () => const LinearProgressIndicator(),
        error: (e, _) => Text(errorText(e)),
        data: (list) => list.isEmpty
            ? Text('images_empty'.tr(),
                style: TextStyle(
                    color: Theme.of(context).colorScheme.onSurfaceVariant))
            : Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  for (final image in list)
                    _Thumb(
                      image: image,
                      isMain: image.imageUrl == widget.product.imageUrl,
                      onMain: canEdit && !_busy
                          ? () => _run(() => ref
                              .read(productServiceProvider)
                              .updateProduct(widget.product.id,
                                  {'image_url': image.imageUrl}))
                          : null,
                      onDelete: canEdit && !_busy ? () => _delete(image) : null,
                    ),
                ],
              ),
      ),
    );
  }
}

class _Thumb extends StatelessWidget {
  final ProductImageModel image;
  final bool isMain;
  final VoidCallback? onMain;
  final VoidCallback? onDelete;

  const _Thumb({
    required this.image,
    required this.isMain,
    this.onMain,
    this.onDelete,
  });

  void _view(BuildContext context) => showDialog<void>(
        context: context,
        builder: (context) => Dialog(
          clipBehavior: Clip.antiAlias,
          child: InteractiveViewer(
            child: CachedNetworkImage(
              imageUrl: image.imageUrl,
              errorWidget: (_, __, ___) => const Padding(
                padding: EdgeInsets.all(48),
                child: Icon(Icons.broken_image_outlined, size: 48),
              ),
            ),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 140,
      child: Column(
        children: [
          InkWell(
            onTap: () => _view(context),
            child: Container(
              width: 140,
              height: 140,
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: isMain
                      ? AppColors.secondary
                      : Theme.of(context).colorScheme.outline,
                  width: isMain ? 2 : 1,
                ),
              ),
              child: CachedNetworkImage(
                imageUrl: image.imageUrl,
                memCacheWidth: 420,
                fit: BoxFit.cover,
                errorWidget: (_, __, ___) =>
                    const Icon(Icons.broken_image_outlined),
              ),
            ),
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (isMain || onMain != null)
                IconButton(
                  icon: Icon(isMain ? Icons.star : Icons.star_border,
                      size: 20, color: AppColors.secondary),
                  tooltip: (isMain ? 'image_main' : 'image_set_main').tr(),
                  onPressed: isMain ? null : onMain,
                ),
              if (onDelete != null)
                IconButton(
                  icon: const Icon(Icons.delete_outline, size: 20),
                  tooltip: 'delete'.tr(),
                  onPressed: onDelete,
                ),
            ],
          ),
        ],
      ),
    );
  }
}
