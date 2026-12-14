import 'package:flutter/material.dart';

import '../mascot/mascot.dart';
import '../parent/camera_consent.dart';
import '../parent/parent_settings.dart';
import '../study/study_setup_page.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  int _finished = 0;

  Future<void> _loadGrowth() async {
    final n = await Growth.count();
    if (mounted) setState(() => _finished = n);
  }

  @override
  void initState() {
    super.initState();
    _loadGrowth();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (await ParentSettings.cameraEnabled() == null && mounted) {
        await showCameraConsent(context);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('哇底家'),
        actions: [
          IconButton(
            tooltip: '家長設定',
            icon: const Icon(Icons.settings),
            onPressed: () => showParentSettings(context),
          ),
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(child: Mascot(Growth.homePose(Growth.stageFor(_finished)))),
            if (_finished > 0) ...[
              const SizedBox(height: 8),
              Text(
                '已經一起寫完 $_finished 次',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ],
            const SizedBox(height: 16),
            Text(
              '準備寫作業囉！',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.headlineMedium,
            ),
            const SizedBox(height: 32),
            FilledButton.icon(
              icon: const Icon(Icons.menu_book, size: 32),
              label: const Text('讀書小幫手'),
              onPressed: () async {
                await Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const StudySetupPage()),
                );
                _loadGrowth();
              },
            ),
          ],
        ),
      ),
    );
  }
}
