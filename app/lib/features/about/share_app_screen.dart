import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/theme.dart';
import '../../widgets/ui.dart';

const appSiteUrl = 'https://reckip.github.io/reckipvault-app/';
const appWebUrl = 'https://reckip.github.io/reckipvault-app/app/';
const appApkUrl = 'https://github.com/RecKip/reckipvault-app/releases/latest/download/RecKip-Vault.apk';

const _inviteText = 'I keep my family\'s documents, ID cards and reminders in RecKip Vault. '
    'Get it for Android, iPhone or the web: $appSiteUrl';

/// Invite someone to install RecKip Vault: QR code, link, and the share sheet.
class ShareAppScreen extends StatelessWidget {
  const ShareAppScreen({super.key});

  Future<void> _copy(BuildContext context, String link) async {
    await Clipboard.setData(ClipboardData(text: link));
    if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Link copied')));
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    const color = Color(0xFF534AB7);
    return Scaffold(
      appBar: AppBar(title: const Text('Share RecKip Vault')),
      body: PageBody(children: [
        ColorHero(
          color: color,
          icon: Icons.ios_share_rounded,
          child: Column(children: [
            Text('Invite someone to RecKip Vault', textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 6),
            Text('They scan the code or open the link, then pick Android, iPhone or web.',
                textAlign: TextAlign.center, style: TextStyle(color: c.muted, fontSize: 13.5)),
            const SizedBox(height: 18),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20), boxShadow: [
                BoxShadow(color: color.withValues(alpha: 0.2), blurRadius: 20, offset: const Offset(0, 8)),
              ]),
              child: QrImageView(data: appSiteUrl, size: 180, padding: EdgeInsets.zero, backgroundColor: Colors.white),
            ),
            const SizedBox(height: 18),
            Wrap(alignment: WrapAlignment.center, spacing: 10, runSpacing: 10, children: [
              FilledButton.icon(
                onPressed: () => Share.share(_inviteText, subject: 'RecKip Vault'),
                icon: const Icon(Icons.share_rounded, size: 20),
                label: const Text('Share invite'),
              ),
              OutlinedButton.icon(
                onPressed: () => _copy(context, appSiteUrl),
                icon: const Icon(Icons.link_rounded, size: 20),
                label: const Text('Copy link'),
              ),
            ]),
          ]),
        ),
        const SectionLabel('Where they can get it'),
        Group(children: [
          _LinkRow(icon: Icons.android_rounded, color: const Color(0xFF0F6E56), title: 'Android', subtitle: 'Download the app (APK)', url: appApkUrl, onCopy: () => _copy(context, appApkUrl)),
          _LinkRow(icon: Icons.phone_iphone_rounded, color: const Color(0xFF185FA5), title: 'iPhone', subtitle: 'Install options on the website', url: '${appSiteUrl}#download', onCopy: () => _copy(context, '${appSiteUrl}#download')),
          _LinkRow(icon: Icons.language_rounded, color: const Color(0xFF993556), title: 'Web', subtitle: 'Use it in any browser', url: appWebUrl, onCopy: () => _copy(context, appWebUrl)),
        ]),
        const SizedBox(height: 14),
        Text('Each person gets their own private RecKip Vault. To give someone access to a profile, use Sharing in Settings.',
            textAlign: TextAlign.center, style: TextStyle(color: c.muted, fontSize: 12.5)),
      ]),
    );
  }
}

class _LinkRow extends StatelessWidget {
  const _LinkRow({required this.icon, required this.color, required this.title, required this.subtitle, required this.url, required this.onCopy});
  final IconData icon;
  final Color color;
  final String title, subtitle, url;
  final VoidCallback onCopy;

  @override
  Widget build(BuildContext context) {
    return AppRow(
      leading: IconTile(icon: icon, size: 34, color: color),
      title: title,
      subtitle: subtitle,
      onTap: () => launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication),
      trailing: IconButton(tooltip: 'Copy link', icon: const Icon(Icons.copy_rounded, size: 20), onPressed: onCopy),
    );
  }
}
