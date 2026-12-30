import 'package:flutter/material.dart';

import '../data/update.dart';
import 'app.dart';
import 'look.dart';

/// A new version is out: what's in it, and getting it.
Future<void> showUpdate(BuildContext context) {
  final u = context.app.updater;
  final r = u.release;
  if (r == null) return Future.value();
  return showDialog<void>(
    context: context,
    builder: (d) => ListenableBuilder(
      listenable: u,
      builder: (_, _) {
        final l = Look.of(d);
        final loading = u.state == UpdateState.downloading;
        final failed = u.state == UpdateState.failed;
        return AlertDialog(
          scrollable: true,
          title: Text('MyTube ${r.version} is here'),
          content: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(r.notes.isEmpty ? 'A newer version of the app.' : r.notes),
              if (loading || failed) const SizedBox(height: 16),
              if (loading) ...[
                Text('Downloading ${u.percent}%', style: TextStyle(fontSize: 13, color: l.soft)),
                const SizedBox(height: 8),
                LinearProgressIndicator(value: u.percent / 100, color: l.link, backgroundColor: l.chip),
              ],
              if (failed) Text('Update failed: ${u.error}', style: TextStyle(fontSize: 13, color: l.soft)),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(d), child: const Text('Later')),
            TextButton(onPressed: loading ? null : u.install, child: Text(failed ? 'Try again' : 'Update')),
          ],
        );
      },
    ),
  );
}

/// The row in Settings: how the update stands, and what a tap does now.
class UpdateTile extends StatelessWidget {
  const UpdateTile({super.key});

  @override
  Widget build(BuildContext context) {
    final u = context.app.updater;
    final l = Look.of(context);
    return ListenableBuilder(
      listenable: u,
      builder: (context, _) {
        final there = u.release;
        final (title, about) = switch (u.state) {
          UpdateState.idle => ('Check for updates', 'Version ${u.version}'),
          UpdateState.checking => ('Check for updates', 'Checking…'),
          UpdateState.latest => ('Check for updates', 'Version ${u.version} is the latest'),
          UpdateState.found => ('Update to ${there!.version}', 'Tap to download and install'),
          UpdateState.downloading => ('Update to ${there!.version}', 'Downloading ${u.percent}%'),
          UpdateState.ready => ('Update to ${there!.version}', 'Downloaded. Tap to install'),
          UpdateState.failed => (
            there == null ? 'Check for updates' : 'Update to ${there.version}',
            'Failed: ${u.error}. Tap to try again',
          ),
        };
        final busy = u.state == UpdateState.checking || u.state == UpdateState.downloading;
        return ListTile(
          title: Text(title, style: TextStyle(fontSize: 16, color: l.text)),
          subtitle: Text(about, style: TextStyle(fontSize: 13, color: l.soft)),
          trailing: busy
              ? SizedBox.square(
                  dimension: 20,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: l.soft,
                    value: u.state == UpdateState.downloading ? u.percent / 100 : null,
                  ),
                )
              : null,
          onTap: busy ? null : () => there == null ? u.check() : showUpdate(context),
        );
      },
    );
  }
}
