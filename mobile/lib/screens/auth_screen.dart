import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../providers/auth_provider.dart';
import '../theme/app_theme.dart';
import '../widgets/gradient_button.dart';
import '../widgets/asset_or_fallback.dart';
import 'catalog_screen.dart';
import '../utils/page_transitions.dart';
import '../utils/friendly_error.dart';

/// Login / Sign Up — full-screen background image with a rounded auth panel
/// that slides up from the bottom, per the "background image + bottom
/// sliding panel, Login/Sign Up module anchored at the bottom" brief.
///
/// Sign Up is a 2-step onboarding wizard rather than one long scrolling
/// form: Step 1 collects Name + Password (no username — the backend derives
/// a unique one from the name automatically), Step 2 collects Age + Gender
/// (Male/Female only) and ends in the Create Account button. Login stays a
/// single step (username + password) since there's nothing to walk through.
/// No phone number field anywhere — this app is username+password+JWT only.
class AuthScreen extends StatefulWidget {
  const AuthScreen({super.key});

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> with SingleTickerProviderStateMixin {
  bool _isLogin = true;
  // Sign-up wizard step: 0 = Name + Password, 1 = Age + Gender. Irrelevant
  // while _isLogin is true.
  int _signupStep = 0;

  final _nameController = TextEditingController();
  final _usernameController = TextEditingController();
  final _passwordController = TextEditingController();
  final _ageController = TextEditingController();
  String? _gender;
  String? _errorMessage;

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
    _usernameController.dispose();
    _passwordController.dispose();
    _ageController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final password = _passwordController.text.trim();

    if (_isLogin) {
      final username = _usernameController.text.trim();
      if (username.isEmpty || password.isEmpty) {
        setState(() => _errorMessage = 'Please enter username and password');
        return;
      }
      setState(() => _errorMessage = null);
      final authProvider = Provider.of<AuthProvider>(context, listen: false);
      try {
        await authProvider.login(username, password);
        if (mounted) {
          Navigator.pushReplacement(context, fastRoute(const CatalogScreen()));
        }
      } catch (e) {
        setState(() => _errorMessage = friendlyErrorMessage(e, action: 'logging in'));
      }
      return;
    }

    // Sign up — this only ever runs from step 2 (Age + Gender); Name/Password
    // were already validated in _goToStep2 before the user could get here.
    if (_ageController.text.trim().isEmpty || _gender == null) {
      setState(() => _errorMessage = 'Please enter your age and select a gender');
      return;
    }

    setState(() => _errorMessage = null);
    final authProvider = Provider.of<AuthProvider>(context, listen: false);
    try {
      await authProvider.signup(
        password,
        displayName: _nameController.text.trim(),
        age: int.tryParse(_ageController.text.trim()),
        gender: _gender,
      );
      if (mounted) {
        Navigator.pushReplacement(context, fastRoute(const CatalogScreen()));
      }
    } catch (e) {
      setState(() => _errorMessage = friendlyErrorMessage(e, action: 'creating your account'));
    }
  }

  /// Step 1 → Step 2: validate Name + Password, then advance the wizard
  /// without submitting anything yet.
  void _goToStep2() {
    final name = _nameController.text.trim();
    final password = _passwordController.text.trim();
    if (name.isEmpty) {
      setState(() => _errorMessage = 'Please enter your name');
      return;
    }
    if (password.length < 6) {
      setState(() => _errorMessage = 'Password must be at least 6 characters');
      return;
    }
    setState(() {
      _errorMessage = null;
      _signupStep = 1;
    });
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
          // Full-screen background — real asset once uploaded, otherwise a
          // dark premium gradient so the layout still reads correctly today.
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
          // Scrim so the panel and any top branding stay legible regardless
          // of what the background image looks like.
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
                // Real logo image, not the text wordmark — same asset the
                // Splash Screen now uses, per explicit direction to keep
                // both screens consistent and drop the text-based mark
                // everywhere it still appeared.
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
                if (!_isLogin && _signupStep == 1)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: GestureDetector(
                      onTap: () => setState(() {
                        _signupStep = 0;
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
                    _isLogin
                        ? 'Welcome back'
                        : (_signupStep == 0 ? 'Create your account' : 'Just a little more'),
                    style: const TextStyle(color: AppTheme.textHigh, fontSize: 21, fontWeight: FontWeight.w800),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              _isLogin
                  ? 'Log in to continue your stories'
                  : (_signupStep == 0 ? 'Step 1 of 2 — your name and password' : 'Step 2 of 2 — age and gender'),
              style: const TextStyle(color: AppTheme.textMuted, fontSize: 13),
            ),
            const SizedBox(height: 22),
            _modeToggle(),
            if (!_isLogin) ...[
              const SizedBox(height: 16),
              _stepDots(),
            ],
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
            if (_isLogin) ...[
              _field(label: 'Username', controller: _usernameController, hint: 'Your username'),
              const SizedBox(height: 14),
              _field(label: 'Password', controller: _passwordController, hint: 'Your password', obscure: true),
            ] else if (_signupStep == 0) ...[
              _field(label: 'Name', controller: _nameController, hint: 'Your name'),
              const SizedBox(height: 14),
              _field(label: 'Password', controller: _passwordController, hint: 'At least 6 characters', obscure: true),
            ] else ...[
              _field(label: 'Age', controller: _ageController, hint: 'Your age', keyboardType: TextInputType.number),
              const SizedBox(height: 14),
              const Text('Gender', style: TextStyle(color: AppTheme.textMuted, fontSize: 12.5, fontWeight: FontWeight.w600)),
              const SizedBox(height: 8),
              _genderSelector(),
            ],
            const SizedBox(height: 26),
            GradientButton(
              text: _isLogin ? 'Log In' : (_signupStep == 0 ? 'Continue' : 'Create Account'),
              isLoading: isLoading,
              onPressed: (!_isLogin && _signupStep == 0) ? _goToStep2 : _submit,
            ),
            const SizedBox(height: 10),
          ],
        ),
      ),
    );
  }

  Widget _modeToggle() {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(color: AppTheme.surfaceElevated, borderRadius: BorderRadius.circular(14)),
      child: Row(
        children: [
          Expanded(child: _modeTab('Log In', true)),
          Expanded(child: _modeTab('Sign Up', false)),
        ],
      ),
    );
  }

  Widget _modeTab(String label, bool value) {
    final selected = _isLogin == value;
    return GestureDetector(
      onTap: () => setState(() {
        _isLogin = value;
        _signupStep = 0;
        _errorMessage = null;
      }),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(vertical: 11),
        decoration: BoxDecoration(
          color: selected ? AppTheme.primary : Colors.transparent,
          borderRadius: BorderRadius.circular(11),
        ),
        alignment: Alignment.center,
        child: Text(
          label,
          style: TextStyle(
            color: selected ? Colors.black : AppTheme.textMuted,
            fontWeight: FontWeight.w700,
            fontSize: 13.5,
          ),
        ),
      ),
    );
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

  /// Two small dots marking progress through the sign-up wizard — a subtle,
  /// non-verbose alternative to a progress bar for just 2 steps.
  Widget _stepDots() {
    return Row(
      children: [
        _dot(active: true),
        const SizedBox(width: 6),
        _dot(active: _signupStep == 1),
      ],
    );
  }

  Widget _dot({required bool active}) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      width: active ? 20 : 7,
      height: 7,
      decoration: BoxDecoration(
        color: active ? AppTheme.primary : Colors.white.withOpacity(0.15),
        borderRadius: BorderRadius.circular(4),
      ),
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
}
