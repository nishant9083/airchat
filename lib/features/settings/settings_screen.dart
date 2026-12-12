import 'package:airchat/app/providers/theme_provider.dart';
import 'package:airchat/core/storage/hive_boxes.dart';
import 'package:airchat/features/settings/widgets/theme_mode_picker.dart';
import 'package:hive_ce_flutter/hive_flutter.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final TextEditingController _controller = TextEditingController();
  late Box<dynamic> box;

  @override
  void initState() {
    super.initState();
    box = HiveBoxes.settingsBox;
    _controller.text =
        box.get(SettingsKeys.displayName, defaultValue: 'AirChatUser')
            as String;
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _save() async {
    await box.put('displayName', _controller.text.trim());
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Row(
            children: const [
              Icon(Icons.check_circle, color: Colors.green),
              SizedBox(width: 8),
              Text('Display name saved!'),
            ],
          ),
          backgroundColor: Colors.green[700],
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  Widget _buildProfileCard(ThemeData theme, ColorScheme colorScheme) {
    return Container(
      decoration: BoxDecoration(
        color: colorScheme.secondaryContainer,
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(
            color: colorScheme.primary.withValues(alpha: 0.08),
            blurRadius: 16,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Stack(
            alignment: Alignment.center,
            children: [
              CircleAvatar(
                radius: 38,
                backgroundColor: colorScheme.primary.withValues(alpha: 0.18),
                child: CircleAvatar(
                  radius: 34,
                  backgroundColor: colorScheme.primary,
                  child: Icon(Icons.person, color: Colors.white, size: 38),
                ),
              ),
              // Positioned(
              //   bottom: 0,
              //   right: 0,
              //   child: Material(
              //     color: colorScheme.secondary,
              //     shape: const CircleBorder(),
              //     child: Padding(
              //       padding: const EdgeInsets.all(4.0),
              //       child: Icon(Icons.edit, color: Colors.white, size: 18),
              //     ),
              //   ),
              // ),
            ],
          ),
          const SizedBox(height: 18),
          Text(
            'Your Profile',
            style: theme.textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.bold,
              color: colorScheme.primary,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Set your display name for AirChat',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: colorScheme.onSurface.withValues(alpha: .6),
            ),
          ),
          const SizedBox(height: 18),
          TextField(
            controller: _controller,
            decoration: InputDecoration(
              filled: true,
              fillColor: colorScheme.surface.withValues(alpha: .7),
              hintText: 'Enter your display name',
              prefixIcon: Icon(
                Icons.person_outline,
                color: theme.brightness == Brightness.dark
                    ? colorScheme.secondaryContainer
                    : colorScheme.primary,
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16),
                borderSide: BorderSide.none,
              ),
              contentPadding: const EdgeInsets.symmetric(
                vertical: 18,
                horizontal: 16,
              ),
            ),
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _save(),
          ),
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: _save,
              icon: const Icon(Icons.save),
              label: const Text('Save'),
              style: ElevatedButton.styleFrom(
                backgroundColor: colorScheme.primary,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
                elevation: 2,
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Settings', style: TextStyle()),
        elevation: 0,
        // backgroundColor: colorScheme.surface,
        // foregroundColor: colorScheme.onSurface,
        centerTitle: true,
      ),
      body: Container(
        color: colorScheme.surfaceContainerHighest.withValues(alpha: .5),
        child: ListView(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 24),
          children: [
            _buildProfileCard(theme, colorScheme),
            const SizedBox(height: 32),
            // _buildConnectionPrefsCard(theme, colorScheme),
            // const SizedBox(height: 32),
            // Theme toggle section
            Consumer<ThemeProvider>(
              builder: (context, themeProvider, _) {
                return Card(
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(24),
                  ),
                  elevation: 2,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: 20,
                      horizontal: 18,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(Icons.brightness_6, size: 28),
                            const SizedBox(width: 10),
                            Text(
                              'Theme',
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.bold,
                                // color: colorScheme.primary,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Choose your preferred theme mode.',
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: colorScheme.onSurface.withValues(alpha: .6),
                          ),
                        ),
                        const SizedBox(height: 18),
                        const ThemeModePicker(),
                      ],
                    ),
                  ),
                );
              },
            ),
            const SizedBox(height: 32),
            // Add more settings sections here if needed
            Center(
              child: Text(
                'AirChat v1.1.0',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colorScheme.onSurface.withValues(alpha: .5),
                  fontStyle: FontStyle.italic,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
