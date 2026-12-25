
class FaceVerificationController extends GetxController {
  FaceVerificationController({required this.profilePhotoBytes});

  final Uint8List profilePhotoBytes;
  Float32List? _profileEmbedding;
  Float32List? _liveEmbedding;
  final Rxn<Face> detectedFace = Rxn<Face>();

  final Rxn<Size> detectionImageSize = Rxn<Size>();

  // --------------------------------------------------
  // CONFIGURATION
  // --------------------------------------------------

  static const int requiredStableFrames = 8;
  static const int maximumAttempts = 4;

  static const double centerThreshold = 12;
  static const double turnThreshold = 20;

  static const double minimumFaceScore = 0.65;

  // Prototype threshold only. Calibrate before production.
  static const double matchingThreshold = 0.70;

  static const Duration challengeTimeout = Duration(seconds: 30);

  // --------------------------------------------------
  // SERVICES
  // --------------------------------------------------

  FaceDetector? _detector;
  CameraController? _camera;

  final Random _random = Random();

  // --------------------------------------------------
  // OBSERVABLE STATES
  // --------------------------------------------------

  final Rxn<CameraController> cameraController = Rxn<CameraController>();

  final Rx<VerificationStatus> status = VerificationStatus.initial.obs;

  final Rx<FaceChallenge> currentChallenge = FaceChallenge.center.obs;

  final RxString instruction = 'Preparing verification...'.obs;

  final RxString errorMessage = ''.obs;

  final RxBool isCameraReady = false.obs;
  final RxBool isProcessing = false.obs;
  final RxBool isFaceDetected = false.obs;

  final RxDouble similarity = 0.0.obs;

  final RxInt completedChallenges = 0.obs;
  final RxInt totalChallenges = 5.obs;
  final RxInt attempts = 0.obs;

  final Rxn<Uint8List> capturedPhoto = Rxn<Uint8List>();

  // --------------------------------------------------
  // INTERNAL STATE
  // --------------------------------------------------

  List<FaceChallenge> _challenges = [];

  int _challengeIndex = 0;
  int _validFrames = 0;

  bool _isProcessingFrame = false;
  bool _isStarting = false;
  final bool _isDisposed = false;
  bool _verificationCompleted = false;

  Timer? _challengeTimer;

  // --------------------------------------------------
  // GETTERS
  // --------------------------------------------------

  bool get isVerified => status.value == VerificationStatus.verified;

  bool get isFailed => status.value == VerificationStatus.failed;

  bool get isLivenessCompleted =>
      _challengeIndex >= _challenges.length && _challenges.isNotEmpty;

  double get progress {
    if (_challenges.isEmpty) return 0;

    return completedChallenges.value / _challenges.length;
  }

  // --------------------------------------------------
  // INITIALIZATION
  // --------------------------------------------------

  Future<void> startVerification() async {
    if (_isStarting || _isDisposed) return;

    _isStarting = true;

    try {
      status.value = VerificationStatus.initializing;
      errorMessage.value = '';

      _verificationCompleted = false;
      await _initializeDetector();
      await _prepareProfileEmbedding();
      await _initializeCamera();

      if (_isDisposed) return;

      _generateChallenges();

      status.value = VerificationStatus.performingLiveness;

      _updateInstruction();

      await _startCameraStream();
    } catch (e) {
      _setError('Unable to initialize verification: $e');

      CustomToast.showError("Image Should contain Valid Face");
    } finally {
      _isStarting = false;
    }
  }

  // --------------------------------------------------
  // FACE DETECTOR
  // --------------------------------------------------

  Future<void> _initializeDetector() async {
    _detector ??= await FaceDetector.create(
      model: FaceDetectionModel.frontCamera,
      enableTracking: true,
    );
  }

  // --------------------------------------------------
  // PROFILE PHOTO EMBEDDING
  // --------------------------------------------------

  Future<void> _prepareProfileEmbedding() async {
    if (profilePhotoBytes.isEmpty) {
      throw Exception('Profile photo is empty.');
    }

    final faces = await _detector!.detectFacesFromBytes(
      profilePhotoBytes,
      mode: FaceDetectionMode.full,
    );

    if (faces.length > 1) {
      throw Exception('Profile photo must contain exactly one face.');
    }

    _profileEmbedding = await _detector!.getFaceEmbedding(
      faces.first,
      profilePhotoBytes,
    );
  }

  // --------------------------------------------------
  // CAMERA
  // --------------------------------------------------

  Future<void> _initializeCamera() async {
    if (_camera != null && _camera!.value.isInitialized) {
      return;
    }

    final cameras = await availableCameras();

    if (cameras.isEmpty) {
      throw Exception('No camera found.');
    }

    final frontCameras = cameras.where(
      (camera) => camera.lensDirection == CameraLensDirection.front,
    );

    if (frontCameras.isEmpty) {
      throw Exception('Front camera not available.');
    }

    _camera = CameraController(
      frontCameras.first,
      ResolutionPreset.medium,
      enableAudio: false,
      imageFormatGroup: ImageFormatGroup.yuv420,
    );

    await _camera!.initialize();

    if (_isDisposed) {
      await _camera!.dispose();
      _camera = null;
      return;
    }

    cameraController.value = _camera;
    isCameraReady.value = true;
  }

  // --------------------------------------------------
  // RANDOM CHALLENGES
  // --------------------------------------------------

  void _generateChallenges() {
    final movements = [FaceChallenge.left, FaceChallenge.right]
      ..shuffle(_random);

    _challenges = [
      FaceChallenge.center,
      movements[0],
      FaceChallenge.center,
      movements[1],
      FaceChallenge.center,
    ];

    _challengeIndex = 0;
    _validFrames = 0;

    completedChallenges.value = 0;
    totalChallenges.value = _challenges.length;

    currentChallenge.value = _challenges.first;
  }

  void _updateInstruction() {
    if (_challengeIndex >= _challenges.length) {
      return;
    }

    _updateInstructionText();
    _startChallengeTimeout();
  }

  // --------------------------------------------------
  // CHALLENGE TIMEOUT
  // --------------------------------------------------

  void _startChallengeTimeout() {
    _challengeTimer?.cancel();

    _challengeTimer = Timer(challengeTimeout, () {
      if (_isDisposed || _verificationCompleted || isLivenessCompleted) {
        return;
      }

      _setError('Challenge timed out. Please try again.', retry: true);
    });
  }

  // --------------------------------------------------
  // CAMERA STREAM
  // --------------------------------------------------

  Future<void> _startCameraStream() async {
    if (_camera == null || !_camera!.value.isInitialized) {
      throw Exception('Camera is not initialized.');
    }

    if (_camera!.value.isStreamingImages) return;

    await _camera!.startImageStream(_onCameraFrame);
  }

  // void _onCameraFrame(CameraImage image) {
  //   if (_isProcessingFrame || _isDisposed || _verificationCompleted) {
  //     return;
  //   }

  //   _isProcessingFrame = true;
  //   isProcessing.value = true;

  //   unawaited(_processCameraFrame(image));
  // }

  void _onCameraFrame(CameraImage image) {
    if (_isDisposed || _verificationCompleted) return;

    unawaited(_processCameraFrame(image));
  }

  Future<void> _processCameraFrame(CameraImage image) async {
    if (_isProcessingFrame || _isDisposed || _verificationCompleted) {
      return;
    }

    _isProcessingFrame = true;
    isProcessing.value = true;

    try {
      final camera = _camera;
      if (camera == null) return;

      final rotation = rotationForFrame(
        width: image.width,
        height: image.height,
        sensorOrientation: camera.description.sensorOrientation,
        isFrontCamera:
            camera.description.lensDirection == CameraLensDirection.front,
        deviceOrientation: camera.value.deviceOrientation,
      );

      final imageSize = detectionSize(
        width: image.width,
        height: image.height,
        rotation: rotation,
        maxDim: 640,
      );

      final faces = await _detector!.detectFacesFromCameraImage(
        image,
        rotation: rotation,
        mode: FaceDetectionMode.standard,
        maxDim: 640,
      );

      if (_isDisposed || _verificationCompleted) return;

      detectionImageSize.value = imageSize;

      if (faces.isEmpty) {
        detectedFace.value = null;
        isFaceDetected.value = false;
        _validFrames = 0;

        instruction.value = 'Please position your face inside the frame';
        return;
      }

      if (faces.length > 1) {
        detectedFace.value = null;
        isFaceDetected.value = false;
        _validFrames = 0;

        instruction.value = 'Only one person should be visible';
        return;
      }

      final face = faces.first;

      detectedFace.value = face;
      isFaceDetected.value = true;

      if (face.score < minimumFaceScore) {
        _validFrames = 0;
        instruction.value = 'Keep your face clearly visible';
        return;
      }

      status.value = VerificationStatus.performingLiveness;

      _checkChallenge(face);
    } catch (e) {
      AppLogger.e('Camera frame processing error: $e');
    } finally {
      _isProcessingFrame = false;
      isProcessing.value = false;
    }
  }
  // --------------------------------------------------
  // FACE DIRECTION
  // --------------------------------------------------

  FaceDirection _getFaceDirection(Face face) {
    final double? yaw = face.headEulerAngleY;

    if (yaw == null) {
      return FaceDirection.unknown;
    }

    if (yaw < -turnThreshold) {
      return FaceDirection.left;
    }

    if (yaw > turnThreshold) {
      return FaceDirection.right;
    }

    if (yaw.abs() <= centerThreshold) {
      return FaceDirection.center;
    }

    return FaceDirection.unknown;
  }

  // --------------------------------------------------
  // CHALLENGE VALIDATION
  // --------------------------------------------------

  void _checkChallenge(Face face) {
    if (isLivenessCompleted || _verificationCompleted) {
      return;
    }

    // Restore the current challenge instruction.
    _updateInstructionText();

    final direction = _getFaceDirection(face);
    final expected = currentChallenge.value;

    final bool isValid = switch (expected) {
      FaceChallenge.center => direction == FaceDirection.center,
      FaceChallenge.left => direction == FaceDirection.left,
      FaceChallenge.right => direction == FaceDirection.right,
    };

    if (!isValid) {
      _validFrames = 0;
      return;
    }

    _validFrames++;

    if (_validFrames >= requiredStableFrames) {
      _completeCurrentChallenge();
    }
  }

  void _updateInstructionText() {
    switch (currentChallenge.value) {
      case FaceChallenge.center:
        instruction.value = 'Look straight at the camera';
        break;

      case FaceChallenge.left:
        instruction.value = 'Turn your face to the right';
        break;

      case FaceChallenge.right:
        instruction.value = 'Turn your face to the left';
        break;
    }
  }

  void _completeCurrentChallenge() {
    _challengeTimer?.cancel();

    _validFrames = 0;

    _challengeIndex++;

    completedChallenges.value = _challengeIndex;

    if (isLivenessCompleted) {
      unawaited(_captureAndCompare());
      return;
    }

    currentChallenge.value = _challenges[_challengeIndex];

    _updateInstruction();
  }

  // --------------------------------------------------
  // CAPTURE LIVE PHOTO
  // --------------------------------------------------

  Future<void> _captureAndCompare() async {
    if (_verificationCompleted) return;

    _verificationCompleted = true;

    try {
      _challengeTimer?.cancel();

      status.value = VerificationStatus.capturingPhoto;

      instruction.value = 'Capturing your selfie...';

      if (_camera == null) {
        throw Exception('Camera is unavailable.');
      }

      if (_camera!.value.isStreamingImages) {
        await _camera!.stopImageStream();
      }

      if (_isDisposed) return;

      final photo = await _camera!.takePicture();

      final liveBytes = await photo.readAsBytes();

      if (_isDisposed) return;

      capturedPhoto.value = liveBytes;

      await _compareFaces(liveBytes);
    } catch (e) {
      _setError('Photo capture failed: $e');
    }
  }

  // --------------------------------------------------
  // FACE MATCHING
  // --------------------------------------------------

  Future<void> _compareFaces(Uint8List liveBytes) async {
    try {
      status.value = VerificationStatus.matchingFace;

      instruction.value = 'Comparing your profile photo...';

      final liveFaces = await _detector!.detectFacesFromBytes(
        liveBytes,
        mode: FaceDetectionMode.standard,
      );

      if (liveFaces.length != 1) {
        throw Exception('Please capture a clear selfie with exactly one face.');
      }

      // Returns Float32List.
      _liveEmbedding = await _detector!.getFaceEmbedding(
        liveFaces.first,
        liveBytes,
      );

      final profileEmbedding = _profileEmbedding;
      final liveEmbedding = _liveEmbedding;

      if (profileEmbedding == null || liveEmbedding == null) {
        throw Exception('Face embedding is unavailable.');
      }

      // Both arguments are Float32List.
      final double score = FaceDetector.compareFaces(
        profileEmbedding,
        liveEmbedding,
      );
      AppLogger.w("SCORE $score");
      similarity.value = score;

      if (score >= matchingThreshold) {
        status.value = VerificationStatus.verified;

        instruction.value = 'Face matching successful!';
      } else {
        status.value = VerificationStatus.failed;

        instruction.value = 'Your face does not match the profile photo.';
      }
    } catch (e) {
      _setError('Face matching failed: $e');
    }
  }

  // --------------------------------------------------
  // RETRY
  // --------------------------------------------------

  Future<void> retryVerification() async {
    if (_isDisposed) return;

    if (attempts.value >= maximumAttempts) {
      status.value = VerificationStatus.failed;

      errorMessage.value = 'Maximum verification attempts reached.';

      instruction.value = errorMessage.value;

      return;
    }

    attempts.value++;

    _challengeTimer?.cancel();

    await _stopCameraStream();

    _verificationCompleted = false;
    _validFrames = 0;
    _challengeIndex = 0;

    isFaceDetected.value = false;
    capturedPhoto.value = null;
    similarity.value = 0;
    errorMessage.value = '';

    _generateChallenges();

    status.value = VerificationStatus.performingLiveness;

    _updateInstruction();

    try {
      await _startCameraStream();
    } catch (e) {
      _setError('Unable to restart camera: $e');
    }
  }

  // --------------------------------------------------
  // CAMERA STREAM STOP
  // --------------------------------------------------

  Future<void> _stopCameraStream() async {
    if (_camera?.value.isStreamingImages == true) {
      await _camera!.stopImageStream();
    }
  }

  // --------------------------------------------------
  // ERROR HANDLING
  // --------------------------------------------------

  void _setError(String message, {bool retry = false}) {
    _challengeTimer?.cancel();

    _verificationCompleted = true;

    errorMessage.value = message;
    instruction.value = message;

    status.value = retry
        ? VerificationStatus.retryRequired
        : VerificationStatus.failed;

    unawaited(_stopCameraStream());
  }

  // --------------------------------------------------
  // RESET
  // --------------------------------------------------

  Future<void> resetVerification() async {
    _challengeTimer?.cancel();

    await _stopCameraStream();

    _verificationCompleted = false;

    _challengeIndex = 0;
    _validFrames = 0;

    completedChallenges.value = 0;
    capturedPhoto.value = null;

    similarity.value = 0;
    errorMessage.value = '';

    isFaceDetected.value = false;

    status.value = VerificationStatus.initial;
    instruction.value = 'Ready to verify';

    _generateChallenges();
  }

  // --------------------------------------------------
  // DISPOSE
  // --------------------------------------------------

  Future<void> _disposeResources() async {
    _challengeTimer?.cancel();

    try {
      await _stopCameraStream();
    } catch (_) {}

    try {
      await _camera?.dispose();
    } catch (_) {}

    try {
      await _detector?.dispose();
    } catch (_) {}

    _camera = null;
    _detector = null;

    cameraController.value = null;

    isCameraReady.value = false;
  }

  @override
  void onInit() {
    super.onInit();
    unawaited(startVerification());
  }

  @override
  void onClose() {
    _challengeTimer?.cancel();
    unawaited(_disposeResources());
    super.onClose();
  }
}
