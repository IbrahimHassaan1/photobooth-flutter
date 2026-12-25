/// Gallery screen (US3): lists recent saved photos from the metadata store and
/// lets the operator reveal the file locally (NFR-05: local, explicit action).
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:open_filex/open_filex.dart';
import 'package:provider/provider.dart';

import '../pipeline/photo_repository.dart';

class GalleryScreen extends StatefulWidget {
  const GalleryScreen({super.key});

  @override
  State<GalleryScreen> createState() => _GalleryScreenState();
}

class _GalleryScreenState extends State<GalleryScreen> {
  List<StoredPhoto> _photos = const [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final repo = context.read<PhotoRepository>();
    final photos = await repo.recentPhotos();
    if (mounted) {
      setState(() {
        _photos = photos;
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_photos.isEmpty) {
      return const _EmptyGallery();
    }
    return RefreshIndicator(
      onRefresh: _load,
      child: GridView.builder(
        padding: const EdgeInsets.all(16),
        gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
            maxCrossAxisExtent: 220, childAspectRatio: 0.9),
        itemCount: _photos.length,
        itemBuilder: (context, index) {
          final photo = _photos[index];
          return _GalleryTile(
            photo: photo,
            onOpen: () => OpenFilex.open(photo.filePath),
          );
        },
      ),
    );
  }
}

class _GalleryTile extends StatelessWidget {
  const _GalleryTile({required this.photo, required this.onOpen});

  final StoredPhoto photo;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final file = File(photo.filePath);
    final exists = file.existsSync();
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onOpen,
        child: Column(
          children: [
            Expanded(
              child: exists
                  ? Image.file(file, fit: BoxFit.cover, width: double.infinity)
                  : const Center(child: Icon(Icons.broken_image_outlined)),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 6, 8, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(photo.source,
                      style: Theme.of(context).textTheme.labelLarge),
                  Text('${photo.width}×${photo.height} · ${photo.format}',
                      style: Theme.of(context).textTheme.bodySmall),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _EmptyGallery extends StatelessWidget {
  const _EmptyGallery();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.photo_library_outlined, size: 48),
          const SizedBox(height: 12),
          const Text('No photos saved yet'),
          Text('Finished booth sessions appear here.',
              style: Theme.of(context).textTheme.bodySmall),
        ],
      ),
    );
  }
}
