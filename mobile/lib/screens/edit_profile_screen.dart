import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../providers/auth_provider.dart';
import '../theme/app_theme.dart';
import '../widgets/gradient_button.dart';
import '../widgets/user_avatar.dart';
import '../widgets/asset_or_fallback.dart';
import '../widgets/pressable_scale.dart';
import '../utils/friendly_error.dart';

/// Profile Details — shows Name, Age, Gender, and Username, and lets the
/// user edit everything except Username (fixed for good after account
/// creation, per the auto-generated-username signup flow). Backed by
/// PUT /users/me, which only ever accepts display_name/age/gender — the
/// backend itself has no route capable of changing username, so this is
/// enforced on both ends, not just visually here.
class EditProfileScreen extends StatefulWidget {
  const EditProfileScreen({super.key});

  @override
  State<EditProfileScreen> createState() => _EditProfileScreenState();
}

class _EditProfileScreenState extends State<EditProfileScreen> {
  late final TextEditingController _nameController;
  late final TextEditingController _ageController;
  String? _gender;
  int? _avatarIndex;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final user = context.read<AuthProvider>().user;
    _nameController = TextEditingController(text: user?.displayName ?? user?.username ?? '');
    _ageController = TextEditingController(text: user?.age?.toString() ?? '');
    _gender = user?.gender;
    _avatarIndex = user?.avatarIndex;
  }

  @override
  void dispose() {
    _nameController.dispose();
    _ageController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final name = _nameController.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Name cannot be empty');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await context.read<AuthProvider>().updateProfile(
            displayName: name,
            age: int.tryParse(_ageController.text.trim()),
            gender: _gender,
            avatarIndex: _avatarIndex,
          );
      if (mounted) Navigator.pop(context);
    } catch (e) {
      setState(() {
        _error = friendlyErrorMessage(e, action: 'saving your profile');
        _saving = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final username = context.watch<AuthProvider>().user?.username ?? '';

    return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: AppBar(
        backgroundColor: AppTheme.background,
        elevation: 0,
        leading: IconButton(icon: const Icon(Icons.arrow_back_rounded, color: AppTheme.textHigh), onPressed: () => Navigator.pop(context)),
        title: const Text('Profile Details', style: TextStyle(color: AppTheme.textHigh, fontSize: 17, fontWeight: FontWeight.w700)),
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          if (_error != null) ...[
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppTheme.danger.withOpacity(0.12),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppTheme.danger.withOpacity(0.35)),
              ),
              child: Text(_error!, style: const TextStyle(color: AppTheme.danger, fontSize: 12.5)),
            ),
            const SizedBox(height: 18),
          ],

          Center(
            child: UserAvatar(
              avatarIndex: _avatarIndex,
              displayName: _nameController.text,
              size: 88,
              borderWidth: 2.5,
            ),
          ),
          const SizedBox(height: 16),
          const Text('Avatar', style: TextStyle(color: AppTheme.textMuted, fontSize: 12.5, fontWeight: FontWeight.w600)),
          const SizedBox(height: 10),
          _avatarPicker(),

          const SizedBox(height: 22),
          const Text('Full Name', style: TextStyle(color: AppTheme.textMuted, fontSize: 12.5, fontWeight: FontWeight.w600)),
          const SizedBox(height: 7),
          _textField(controller: _nameController),

          const SizedBox(height: 18),
          const Text('Username', style: TextStyle(color: AppTheme.textMuted, fontSize: 12.5, fontWeight: FontWeight.w600)),
          const SizedBox(height: 7),
          // Read-only — username is fixed for good after signup, this row
          // only displays it.
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            decoration: BoxDecoration(
              color: AppTheme.surfaceElevated.withOpacity(0.5),
              borderRadius: BorderRadius.circular(13),
              border: Border.all(color: Colors.white.withOpacity(0.05)),
            ),
            child: Row(
              children: [
                Expanded(child: Text('@$username', style: TextStyle(color: AppTheme.textMuted.withOpacity(0.9), fontSize: 14))),
                Icon(Icons.lock_outline_rounded, color: AppTheme.textFaint, size: 15),
              ],
            ),
          ),

          const SizedBox(height: 18),
          const Text('Age', style: TextStyle(color: AppTheme.textMuted, fontSize: 12.5, fontWeight: FontWeight.w600)),
          const SizedBox(height: 7),
          _textField(controller: _ageController, keyboardType: TextInputType.number),

          const SizedBox(height: 18),
          const Text('Gender', style: TextStyle(color: AppTheme.textMuted, fontSize: 12.5, fontWeight: FontWeight.w600)),
          const SizedBox(height: 8),
          _genderSelector(),

          const SizedBox(height: 30),
          GradientButton(text: 'Save Changes', isLoading: _saving, onPressed: _save),
        ],
      ),
    );
  }

  Widget _textField({required TextEditingController controller, TextInputType? keyboardType}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      decoration: BoxDecoration(
        color: AppTheme.surfaceElevated,
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: Colors.white.withOpacity(0.07)),
      ),
      child: TextField(
        controller: controller,
        keyboardType: keyboardType,
        style: const TextStyle(color: AppTheme.textHigh, fontSize: 14),
        decoration: const InputDecoration(
          border: InputBorder.none,
          isDense: true,
          contentPadding: EdgeInsets.symmetric(vertical: 14),
        ),
      ),
    );
  }

  // 7 predefined avatars in a single scrollable row — a grid would work
  // too, but a row keeps this compact and lets the rest of the form stay
  // above the fold instead of pushing everything down.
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
                  // Same slight zoom as UserAvatar (see user_avatar.dart) so
                  // the picker thumbnails match how the avatar actually
                  // looks once selected, instead of the thumbnail showing
                  // more edge/background than the saved result does.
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
                      alignment: Alignment.center,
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
