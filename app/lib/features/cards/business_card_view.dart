import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../core/theme.dart';
import '../../core/vcard.dart';
import '../../data/providers.dart';
import '../../models/models.dart';

/// Picks white or dark text for a background colour.
String contrastText(String bgHex) {
  final c = hexColor(bgHex);
  return c.computeLuminance() > 0.5 ? '#1F2A44' : '#FFFFFF';
}

/// The rendered card (standard 85 × 55 mm proportions). Used for preview,
/// the shareable image and the list thumbnails.
class BusinessCardView extends ConsumerWidget {
  const BusinessCardView({super.key, required this.card, this.showQr = true, this.logoBytes});

  final BusinessCard card;
  final bool showQr;

  /// For the editor preview before the logo is uploaded.
  final Uint8List? logoBytes;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bg = hexColor(card.themeColor);
    final fg = hexColor(card.textColor);
    final muted = fg.withValues(alpha: 0.75);
    final logo = logoBytes ??
        (card.logoPath == null ? null : ref.watch(cardLogoProvider(card.logoPath!)).valueOrNull);

    return AspectRatio(
      aspectRatio: 85 / 55,
      child: LayoutBuilder(builder: (context, box) {
        final s = box.maxWidth / 340; // scale everything with card width
        final contacts = <(IconData, String)>[
          if (_has(card.mobile)) (Icons.smartphone, card.mobile!),
          if (_has(card.phone)) (Icons.call_outlined, card.phone!),
          if (_has(card.email)) (Icons.mail_outline, card.email!),
          if (_has(card.website)) (Icons.language, card.website!),
          if (_has(card.address)) (Icons.place_outlined, card.address!),
        ];
        return Container(
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(14 * s),
            border: card.themeColor.toUpperCase() == '#FFFFFF'
                ? Border.all(color: Theme.of(context).colorScheme.outlineVariant)
                : null,
          ),
          padding: EdgeInsets.all(18 * s),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            // Top: the logo on the right; the company name only when there's no logo.
            SizedBox(
              height: 30 * s,
              child: Row(children: [
                if (logo == null && _has(card.company))
                  Expanded(
                    child: Text(card.company!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: fg, fontSize: 13 * s, fontWeight: FontWeight.w600, letterSpacing: 0.3)),
                  )
                else
                  const Spacer(),
                if (logo != null)
                  ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: 120 * s),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(4 * s),
                      child: Image.memory(logo, height: 30 * s, fit: BoxFit.contain, alignment: Alignment.centerRight),
                    ),
                  ),
              ]),
            ),
            Expanded(
              child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.end, children: [
                    Text(card.fullName.isEmpty ? 'Your name' : card.fullName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: fg, fontSize: 20 * s, fontWeight: FontWeight.w600)),
                    if (_has(card.jobTitle))
                      Text(card.jobTitle!,
                          maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(color: muted, fontSize: 11.5 * s)),
                    SizedBox(height: 10 * s),
                    for (final (icon, text) in contacts.take(4))
                      Padding(
                        padding: EdgeInsets.only(top: 2 * s),
                        child: Row(children: [
                          Icon(icon, size: 11 * s, color: muted),
                          SizedBox(width: 5 * s),
                          Expanded(
                            child: Text(text,
                                maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: fg, fontSize: 10.5 * s)),
                          ),
                        ]),
                      ),
                  ]),
                ),
                if (showQr) ...[
                  SizedBox(width: 12 * s),
                  Container(
                    padding: EdgeInsets.all(5 * s),
                    decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(6 * s)),
                    child: QrImageView(
                      data: buildVCard(card),
                      size: 72 * s,
                      padding: EdgeInsets.zero,
                      errorCorrectionLevel: QrErrorCorrectLevel.L,
                    ),
                  ),
                ],
              ]),
            ),
          ]),
        );
      }),
    );
  }

  static bool _has(String? v) => v != null && v.trim().isNotEmpty;
}
