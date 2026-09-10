import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:firebase_auth/firebase_auth.dart' hide AuthProvider;
import '../providers/auth_provider.dart';
import '../theme/app_theme.dart';
import '../widgets/gradient_button.dart';
import '../widgets/asset_or_fallback.dart';
import '../widgets/pressable_scale.dart';
import 'catalog_screen.dart';
import '../utils/page_transitions.dart';
import '../utils/friendly_error.dart';

/// Login / Sign Up — full-screen background image with a rounded auth panel
/// that slides up from the bottom, implementing Firebase Phone Number + OTP.
///
/// Flow:
/// Step 0: Collect Name & Mobile Number. Click Continue to send OTP.
/// Step 1: Verify OTP code (supports automatic SMS retrieval).
/// Step 2 (Conditional onboarding for new users): Collect Age & Gender.
class AuthScreen extends StatefulWidget {
  const AuthScreen({super.key});

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> with SingleTickerProviderStateMixin {
  int _currentStep = 0; // 0 = Name/Phone, 1 = OTP, 2 = Onboarding (Age/Gender)

  final _nameController = TextEditingController();
  final _phoneController = TextEditingController();
  final _otpController = TextEditingController();
  final _ageController = TextEditingController();
  final _otpFocusNode = FocusNode();
  String? _gender;
  int? _avatarIndex = 0;
  String? _errorMessage;

  String? _verificationId;
  bool _isSendingOtp = false;
  bool _isVerifyingOtp = false;

  late final AnimationController _panelController = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 550),
  );
  late final Animation<Offset> _panelSlide = Tween<Offset>(
    begin: const Offset(0, 0.12),
    end: Offset.zero,
  ).animate(CurvedAnimation(parent: _panelController, curve: Curves.easeOutCubic));
  late final Animation<double> _panelOpacity =
      CurvedAnimation(parent: _panelController, curve: const Interval(0.0, 0.7, curve: Curves.easeOut));

  @override
  void initState() {
    super.initState();
    _panelController.forward();
  }

  @override
  void dispose() {
    _panelController.dispose();
    _nameController.dispose();
    _phoneController.dispose();
    _otpController.dispose();
    _ageController.dispose();
    _otpFocusNode.dispose();
    super.dispose();
  }

  Future<void> _sendOtp() async {
    final phoneNum = _phoneController.text.trim();

    if (phoneNum.isEmpty || phoneNum.length < 10) {
      setState(() => _errorMessage = 'Please enter a valid 10-digit mobile number');
      return;
    }

    FocusScope.of(context).unfocus(); // Dismiss keyboard immediately to feel faster

    setState(() {
      _errorMessage = null;
      _isSendingOtp = true;
    });

    final fullPhone = '+91$phoneNum';

    try {
      await FirebaseAuth.instance.verifyPhoneNumber(
        phoneNumber: fullPhone,
        verificationCompleted: (PhoneAuthCredential credential) async {
          if (!mounted || _isVerifyingOtp) return;
          try {
            setState(() {
              _isVerifyingOtp = true;
              _errorMessage = null;
            });
            final auth = FirebaseAuth.instance;
            final userCredential = await auth.signInWithCredential(credential);
            final idToken = await userCredential.user?.getIdToken();
            if (idToken != null && mounted) {
              await _handleBackendLogin(idToken);
            }
          } catch (e) {
            if (mounted) {
              setState(() => _errorMessage = friendlyErrorMessage(e, action: 'automatic verification'));
            }
          } finally {
            if (mounted) {
              setState(() => _isVerifyingOtp = false);
            }
          }
        },
        verificationFailed: (FirebaseAuthException e) {
          if (!mounted) return;
          setState(() {
            _isSendingOtp = false;
            _errorMessage = friendlyErrorMessage(e, action: 'sending OTP');
          });
        },
        codeSent: (String verificationId, int? resendToken) {
          if (!mounted) return;
          setState(() {
            _isSendingOtp = false;
            _verificationId = verificationId;
            _currentStep = 1; // Go to OTP verification step
            _errorMessage = null;
          });
        },
        codeAutoRetrievalTimeout: (String verificationId) {
          _verificationId = verificationId;
        },
        timeout: const Duration(seconds: 60),
      );
    } catch (e) {
      if (mounted) {
        setState(() {
          _isSendingOtp = false;
          _errorMessage = friendlyErrorMessage(e, action: 'verifying phone number');
        });
      }
    }
  }

  Future<void> _verifyOtp() async {
    if (_isVerifyingOtp) return;

    final otp = _otpController.text.trim();
    if (otp.length < 6) {
      setState(() => _errorMessage = 'Enter correct OTP');
      return;
    }

    if (_verificationId == null) {
      setState(() => _errorMessage = 'Session expired. Please request a new OTP.');
      return;
    }

    FocusScope.of(context).unfocus(); // Dismiss keyboard immediately to feel faster

    try {
      setState(() {
        _isVerifyingOtp = true;
        _errorMessage = null;
      });
      final credential = PhoneAuthProvider.credential(
        verificationId: _verificationId!,
        smsCode: otp,
      );

      final userCredential = await FirebaseAuth.instance.signInWithCredential(credential);
      final idToken = await userCredential.user?.getIdToken();
      if (idToken != null) {
        if (mounted) {
          await _handleBackendLogin(idToken);
        }
      } else {
        throw Exception('Failed to retrieve Firebase ID token');
      }
    } catch (e) {
      if (mounted) {
        setState(() => _errorMessage = friendlyErrorMessage(e, action: 'verifying OTP'));
      }
    } finally {
      if (mounted) {
        setState(() {
          _isVerifyingOtp = false;
        });
      }
    }
  }

  Future<void> _handleBackendLogin(String idToken) async {
    final authProvider = Provider.of<AuthProvider>(context, listen: false);
    try {
      final isNewUser = await authProvider.signInWithFirebase(
        idToken: idToken,
      );

      if (mounted) {
        if (isNewUser) {
          // New user -> Go to onboarding step (Age & Gender)
          setState(() {
            _currentStep = 2;
            _errorMessage = null; // Clear error on transition
          });
        } else {
          // Returning user -> login directly
          Navigator.pushReplacement(context, fastRoute(const CatalogScreen()));
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() => _errorMessage = friendlyErrorMessage(e, action: 'signing in'));
      }
    }
  }

  Future<void> _submitOnboarding() async {
    final name = _nameController.text.trim();
    final ageStr = _ageController.text.trim();
    if (name.isEmpty || ageStr.isEmpty || _gender == null) {
      setState(() => _errorMessage = 'Please fill in all details');
      return;
    }

    final age = int.tryParse(ageStr);
    if (age == null || age < 13 || age > 120) {
      setState(() => _errorMessage = 'Please enter a valid age (13-120)');
      return;
    }

    setState(() => _errorMessage = null);
    final authProvider = Provider.of<AuthProvider>(context, listen: false);
    try {
      final success = await authProvider.completeOnboarding(
        displayName: name,
        age: age,
        gender: _gender!,
        avatarIndex: _avatarIndex ?? 0,
      );
      if (success && mounted) {
        Navigator.pushReplacement(context, fastRoute(const CatalogScreen()));
      }
    } catch (e) {
      setState(() => _errorMessage = friendlyErrorMessage(e, action: 'completing profile'));
    }
  }

  @override
  Widget build(BuildContext context) {
    final isLoading = Provider.of<AuthProvider>(context).isLoading;

    return Scaffold(
      backgroundColor: Colors.black,
      resizeToAvoidBottomInset: true,
      body: Stack(
        fit: StackFit.expand,
        children: [
          // Full-screen background image or premium dark gradient fallback
          AssetOrFallback(
            assetPath: KirdaarAssets.authBackground,
            fit: BoxFit.cover,
            fallback: Container(
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  colors: [Color(0xFF15120A), Colors.black],
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                ),
              ),
            ),
          ),
          // Scrim for panel readability
          Container(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  Colors.black.withOpacity(0.55),
                  Colors.black.withOpacity(0.25),
                  Colors.black.withOpacity(0.85),
                ],
                stops: const [0.0, 0.45, 1.0],
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
              ),
            ),
          ),
          SafeArea(
            child: Column(
              children: [
                const SizedBox(height: 28),
                AssetOrFallback(
                  assetPath: KirdaarAssets.logo,
                  width: 140,
                  fit: BoxFit.contain,
                  fallback: ShaderMask(
                    shaderCallback: (bounds) => const LinearGradient(
                      colors: [Color(0xFF2A2A2A), AppTheme.primary, AppTheme.primaryLight],
                      stops: [0.0, 0.55, 1.0],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ).createShader(bounds),
                    blendMode: BlendMode.srcIn,
                    child: const Text(
                      'KIRDAAR',
                      style: TextStyle(fontSize: 28, fontWeight: FontWeight.w800, letterSpacing: 3, color: Colors.white),
                    ),
                  ),
                ),
                const Spacer(),
                SlideTransition(
                  position: _panelSlide,
                  child: FadeTransition(
                    opacity: _panelOpacity,
                    child: _buildPanel(isLoading),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPanel(bool isLoading) {
    return Container(
      width: double.infinity,
      constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.72),
      padding: const EdgeInsets.fromLTRB(24, 22, 24, 24),
      decoration: const BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Center(
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(color: Colors.white.withOpacity(0.15), borderRadius: BorderRadius.circular(2)),
              ),
            ),
            const SizedBox(height: 20),
            Row(
              children: [
                if (_currentStep == 1)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: GestureDetector(
                      onTap: () => setState(() {
                        _currentStep = 0;
                        _errorMessage = null;
                      }),
                      child: Container(
                        padding: const EdgeInsets.all(6),
                        decoration: BoxDecoration(
                          color: AppTheme.surfaceElevated,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: const Icon(Icons.arrow_back_rounded, color: AppTheme.textHigh, size: 16),
                      ),
                    ),
                  ),
                Expanded(
                  child: Text(
                    _currentStep == 0
                        ? 'Welcome to Kirdaar'
                        : (_currentStep == 1 ? 'Verify Mobile Number' : 'Just a little more'),
                    style: const TextStyle(color: AppTheme.textHigh, fontSize: 21, fontWeight: FontWeight.w800),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              _currentStep == 0
                  ? 'Enter your name and mobile number to continue'
                  : (_currentStep == 1 ? 'An OTP has been sent to +91 ${_phoneController.text}' : 'Complete your profile'),
              style: const TextStyle(color: AppTheme.textMuted, fontSize: 13),
            ),
            const SizedBox(height: 22),
            if (_errorMessage != null) ...[
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppTheme.danger.withOpacity(0.12),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppTheme.danger.withOpacity(0.35)),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.error_outline_rounded, color: AppTheme.danger, size: 18),
                    const SizedBox(width: 8),
                    Expanded(child: Text(_errorMessage!, style: const TextStyle(color: AppTheme.danger, fontSize: 12.5))),
                  ],
                ),
              ),
              const SizedBox(height: 16),
            ],
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 250),
              switchInCurve: Curves.easeOutQuad,
              switchOutCurve: Curves.easeInQuad,
              transitionBuilder: (Widget child, Animation<double> animation) {
                return FadeTransition(
                  opacity: animation,
                  child: SlideTransition(
                    position: Tween<Offset>(
                      begin: const Offset(0.08, 0.0),
                      end: Offset.zero,
                    ).animate(animation),
                    child: child,
                  ),
                );
              },
              child: KeyedSubtree(
                key: ValueKey<int>(_currentStep),
                child: _buildStepContent(),
              ),
            ),
            const SizedBox(height: 26),
            GradientButton(
              text: _currentStep == 0 ? 'Continue' : (_currentStep == 1 ? 'Verify OTP' : 'Complete Setup'),
              isLoading: isLoading || _isSendingOtp || _isVerifyingOtp,
              onPressed: _currentStep == 0 ? _sendOtp : (_currentStep == 1 ? _verifyOtp : _submitOnboarding),
            ),
            const SizedBox(height: 10),
          ],
        ),
      ),
    );
  }

  Widget _buildStepContent() {
    if (_currentStep == 0) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text('Mobile Number', style: TextStyle(color: AppTheme.textMuted, fontSize: 12.5, fontWeight: FontWeight.w600)),
          const SizedBox(height: 7),
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
                decoration: BoxDecoration(
                  color: AppTheme.surfaceElevated,
                  borderRadius: BorderRadius.circular(13),
                  border: Border.all(color: Colors.white.withOpacity(0.07)),
                ),
                child: const Text('+91', style: TextStyle(color: AppTheme.textHigh, fontSize: 14, fontWeight: FontWeight.w700)),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  decoration: BoxDecoration(
                    color: AppTheme.surfaceElevated,
                    borderRadius: BorderRadius.circular(13),
                    border: Border.all(color: Colors.white.withOpacity(0.07)),
                  ),
                  child: TextField(
                    controller: _phoneController,
                    keyboardType: TextInputType.phone,
                    style: const TextStyle(color: AppTheme.textHigh, fontSize: 14),
                    decoration: const InputDecoration(
                      hintText: 'Enter 10-digit number',
                      hintStyle: TextStyle(color: AppTheme.textFaint, fontSize: 13),
                      border: InputBorder.none,
                      isDense: true,
                      contentPadding: EdgeInsets.symmetric(vertical: 14),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      );
    } else if (_currentStep == 1) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text('Verification Code', style: TextStyle(color: AppTheme.textMuted, fontSize: 12.5, fontWeight: FontWeight.w600)),
          const SizedBox(height: 8),
          _otpInputWidget(),
        ],
      );
    } else {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          _field(label: 'Name', controller: _nameController, hint: 'Your name'),
          const SizedBox(height: 14),
          const Text('Choose Avatar', style: TextStyle(color: AppTheme.textMuted, fontSize: 12.5, fontWeight: FontWeight.w600)),
          const SizedBox(height: 8),
          _avatarPicker(),
          const SizedBox(height: 16),
          _field(label: 'Age', controller: _ageController, hint: 'Your age', keyboardType: TextInputType.number),
          const SizedBox(height: 14),
          const Text('Gender', style: TextStyle(color: AppTheme.textMuted, fontSize: 12.5, fontWeight: FontWeight.w600)),
          const SizedBox(height: 8),
          _genderSelector(),
        ],
      );
    }
  }

  Widget _field({
    required String label,
    required TextEditingController controller,
    required String hint,
    bool obscure = false,
    TextInputType? keyboardType,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(color: AppTheme.textMuted, fontSize: 12.5, fontWeight: FontWeight.w600)),
        const SizedBox(height: 7),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          decoration: BoxDecoration(
            color: AppTheme.surfaceElevated,
            borderRadius: BorderRadius.circular(13),
            border: Border.all(color: Colors.white.withOpacity(0.07)),
          ),
          child: TextField(
            controller: controller,
            obscureText: obscure,
            keyboardType: keyboardType,
            style: const TextStyle(color: AppTheme.textHigh, fontSize: 14),
            decoration: InputDecoration(
              hintText: hint,
              hintStyle: const TextStyle(color: AppTheme.textFaint, fontSize: 13),
              border: InputBorder.none,
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(vertical: 14),
            ),
          ),
        ),
      ],
    );
  }

  Widget _genderSelector() {
    const options = [
      {'value': 'male', 'label': 'Male', 'icon': Icons.male_rounded},
      {'value': 'female', 'label': 'Female', 'icon': Icons.female_rounded},
    ];
    return Row(
      children: options.map((opt) {
        final value = opt['value'] as String;
        final selected = _gender == value;
        return Expanded(
          child: Padding(
            padding: EdgeInsets.only(right: value == 'female' ? 0 : 8),
            child: GestureDetector(
              onTap: () => setState(() => _gender = value),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 150),
                padding: const EdgeInsets.symmetric(vertical: 12),
                decoration: BoxDecoration(
                  color: selected ? AppTheme.primary.withOpacity(0.14) : AppTheme.surfaceElevated,
                  borderRadius: BorderRadius.circular(13),
                  border: Border.all(color: selected ? AppTheme.primary : Colors.white.withOpacity(0.07)),
                ),
                child: Column(
                  children: [
                    Icon(opt['icon'] as IconData, size: 18, color: selected ? AppTheme.primary : AppTheme.textMuted),
                    const SizedBox(height: 4),
                    Text(
                      opt['label'] as String,
                      style: TextStyle(
                        color: selected ? AppTheme.primary : AppTheme.textMuted,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      }).toList(),
    );
  }

  Widget _avatarPicker() {
    return SizedBox(
      height: 68,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: KirdaarAssets.avatars.length,
        separatorBuilder: (_, __) => const SizedBox(width: 10),
        itemBuilder: (context, index) {
          final selected = _avatarIndex == index;
          return PressableScale(
            pressedScale: 0.93,
            onTap: () => setState(() => _avatarIndex = index),
            child: Container(
              width: 60,
              height: 60,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: selected ? AppTheme.primary : Colors.white.withOpacity(0.1), width: selected ? 2.5 : 1.5),
                boxShadow: selected
                    ? [BoxShadow(color: AppTheme.primary.withOpacity(0.25), blurRadius: 10, offset: const Offset(0, 3))]
                    : null,
              ),
              clipBehavior: Clip.antiAlias,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Transform.scale(
                    scale: 1.18,
                    child: AssetOrFallback(
                      assetPath: KirdaarAssets.avatars[index],
                      fit: BoxFit.cover,
                      fallback: Container(
                        color: AppTheme.surfaceElevated,
                        child: const Icon(Icons.person_rounded, color: AppTheme.textFaint),
                      ),
                    ),
                  ),
                  if (selected)
                    Container(
                      color: Colors.black.withOpacity(0.15),
                      child: const Icon(Icons.check_circle_rounded, color: AppTheme.primary, size: 22),
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _otpInputWidget() {
    final code = _otpController.text;
    return GestureDetector(
      onTap: () {
        _otpFocusNode.requestFocus();
      },
      child: Stack(
        alignment: Alignment.center,
        children: [
          Opacity(
            opacity: 0,
            child: SizedBox(
              width: 0,
              height: 0,
              child: TextField(
                controller: _otpController,
                focusNode: _otpFocusNode,
                keyboardType: TextInputType.number,
                maxLength: 6,
                autofillHints: const [AutofillHints.oneTimeCode],
                onChanged: (val) {
                  setState(() {});
                  if (val.length == 6) {
                    _verifyOtp();
                  }
                },
                decoration: const InputDecoration(
                  counterText: "",
                ),
              ),
            ),
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: List.generate(6, (index) {
              String char = "";
              if (code.length > index) {
                char = code[index];
              }
              final isFocused = _otpFocusNode.hasFocus &&
                  (code.length == index || (index == 5 && code.length == 6));

              return Expanded(
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 150),
                  margin: EdgeInsets.only(right: index == 5 ? 0 : 8),
                  height: 56,
                  decoration: BoxDecoration(
                    color: AppTheme.surfaceElevated,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: isFocused ? AppTheme.primary : Colors.white.withOpacity(0.07),
                      width: isFocused ? 2 : 1,
                    ),
                    boxShadow: isFocused
                        ? [
                            BoxShadow(
                              color: AppTheme.primary.withOpacity(0.15),
                              blurRadius: 8,
                              offset: const Offset(0, 2),
                            )
                          ]
                        : null,
                  ),
                  child: Center(
                    child: Text(
                      char,
                      style: const TextStyle(
                        color: AppTheme.textHigh,
                        fontSize: 22,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),
              );
            }),
          ),
        ],
      ),
    );
  }
}
