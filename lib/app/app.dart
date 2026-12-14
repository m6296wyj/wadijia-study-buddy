import 'package:flutter/material.dart';

import '../features/home/home_page.dart';
import 'theme.dart';

class KidsAiLearnApp extends StatelessWidget {
  const KidsAiLearnApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '哇底家',
      debugShowCheckedModeBanner: false,
      theme: buildKidsTheme(),
      home: const HomePage(),
    );
  }
}
