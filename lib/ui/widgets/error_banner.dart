/// Recoverable-error banner (FR-11, AC-02/06). Shows the operator-readable
/// message from a [CameraOperationException] and offers Retry when the failure
/// is safe to retry, plus Dismiss. Never blocks the UI.
library;

import 'package:flutter/material.dart';

import '../../domain/camera_errors.dart';

class ErrorBanner extends StatelessWidget {
  const ErrorBanner({
    super.key,
    required this.error,
    required this.onRetry,
    required this.onDismiss,
  });

  final CameraOperationException? error;
  final VoidCallback onRetry;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final e = error;
    if (e == null) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.errorContainer,
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Row(
            children: [
              Icon(Icons.error_outline, color: scheme.onErrorContainer),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  e.userMessage,
                  style: TextStyle(color: scheme.onErrorContainer),
                ),
              ),
              if (e.retryable)
                TextButton(
                  onPressed: onRetry,
                  child: const Text('Retry'),
                ),
              TextButton(
                onPressed: onDismiss,
                child: const Text('Dismiss'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
