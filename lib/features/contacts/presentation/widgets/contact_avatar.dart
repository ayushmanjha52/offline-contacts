import 'package:flutter/material.dart';

import '../../domain/entities/contact.dart';

/// Photo avatar that falls back to initials when there is no image or it
/// cannot load (e.g. offline).
class ContactAvatar extends StatefulWidget {
  const ContactAvatar({super.key, required this.contact, this.radius = 24});

  final Contact contact;
  final double radius;

  @override
  State<ContactAvatar> createState() => _ContactAvatarState();
}

class _ContactAvatarState extends State<ContactAvatar> {
  bool _imageFailed = false;

  @override
  void didUpdateWidget(covariant ContactAvatar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.contact.image != widget.contact.image) _imageFailed = false;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final url = widget.contact.image;
    final showImage = url.isNotEmpty && !_imageFailed;
    return CircleAvatar(
      radius: widget.radius,
      backgroundColor: scheme.primaryContainer,
      foregroundImage: showImage ? NetworkImage(url) : null,
      onForegroundImageError: showImage
          ? (_, _) {
              if (mounted) setState(() => _imageFailed = true);
            }
          : null,
      child: Text(
        widget.contact.initials,
        style: TextStyle(
          color: scheme.onPrimaryContainer,
          fontWeight: FontWeight.w600,
          fontSize: widget.radius * 0.7,
        ),
      ),
    );
  }
}
