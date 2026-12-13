import 'package:flutter_test/flutter_test.dart';
import 'package:kids_ai_learn/features/focus/camera/face_reading.dart';

void main() {
  test('no face means not looking', () {
    final r = classifyFace(facePresent: false);
    expect(r.lookingAtScreen, isFalse);
    expect(r.eyesClosed, isFalse);
  });

  test('facing the screen counts as looking', () {
    final r = classifyFace(
      facePresent: true,
      yaw: 10,
      pitch: -15,
      leftEyeOpen: 0.9,
      rightEyeOpen: 0.8,
    );
    expect(r.lookingAtScreen, isTrue);
    expect(r.eyesClosed, isFalse);
  });

  test('head turned sideways or far up/down is not looking', () {
    expect(classifyFace(facePresent: true, yaw: -50).lookingAtScreen, isFalse);
    expect(classifyFace(facePresent: true, pitch: 40).lookingAtScreen, isFalse);
  });

  test('both eyes closed is detected, one eye (wink) is not', () {
    expect(
      classifyFace(
        facePresent: true,
        leftEyeOpen: 0.05,
        rightEyeOpen: 0.1,
      ).eyesClosed,
      isTrue,
    );
    expect(
      classifyFace(
        facePresent: true,
        leftEyeOpen: 0.05,
        rightEyeOpen: 0.9,
      ).eyesClosed,
      isFalse,
    );
    expect(classifyFace(facePresent: true).eyesClosed, isFalse); // 沒有開合資料
  });
}
