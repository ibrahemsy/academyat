import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../services/auth_service.dart';

class PdfViewerPage extends StatefulWidget {
  const PdfViewerPage({
    required this.title,
    required this.pdfUrl,
    super.key,
  });

  final String title;
  final String pdfUrl;

  @override
  State<PdfViewerPage> createState() => _PdfViewerPageState();
}

class _PdfViewerPageState extends State<PdfViewerPage> {
  bool _opening = false;
  String? _error;

  Future<void> _openExternal() async {
    setState(() {
      _opening = true;
      _error = null;
    });
    try {
      final uri = Uri.parse(widget.pdfUrl);
      final opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!opened) {
        setState(() => _error = 'تعذر فتح ملف PDF في عارض خارجي.');
      }
    } catch (e) {
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _opening = false);
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _openExternal());
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(title: Text(widget.title)),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.picture_as_pdf, size: 64),
                const SizedBox(height: 16),
                Text(widget.title, textAlign: TextAlign.center),
                const SizedBox(height: 8),
                Text(widget.pdfUrl, style: Theme.of(context).textTheme.bodySmall, textAlign: TextAlign.center),
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
                ],
                const SizedBox(height: 24),
                FilledButton.icon(
                  onPressed: _opening ? null : _openExternal,
                  icon: _opening
                      ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.open_in_new),
                  label: const Text('فتح ملف PDF'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
