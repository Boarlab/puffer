import 'package:material_ui/material_ui.dart';

/// The Puffer mark in its colours, or the white mark tinted with [color] where a quiet one suits better, such as an empty page. It is the detailed mark, meant for 64 pixels and up.
class BrandMark extends StatelessWidget {
  const BrandMark({super.key, required this.size, this.color});

  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) => Image.asset(
    color == null
        ? 'assets/brand/puffer-mark-512.png'
        : 'assets/brand/puffer-mark-white-512.png',
    width: size,
    height: size,
    color: color,
    semanticLabel: 'Puffer',
  );
}
