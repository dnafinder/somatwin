import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Scala di colore viridis (dal viola al giallo) per t da 0 a 1.
Color viridis(double t) {
  const st = [
    [68, 1, 84],
    [59, 82, 139],
    [33, 145, 140],
    [94, 201, 98],
    [253, 231, 37],
  ];
  final x = t.clamp(0.0, 1.0) * 4;
  final i = math.min(3, x.floor());
  final f = x - i;
  int ch(int k) => (st[i][k] + (st[i + 1][k] - st[i][k]) * f).round();
  return Color.fromARGB(255, ch(0), ch(1), ch(2));
}
