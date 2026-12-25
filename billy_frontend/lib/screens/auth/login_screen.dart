import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../../theme/app_theme.dart';
import '../../services/api_service.dart';
import '../../services/auth_service.dart';
import '../../providers/app_provider.dart';
import '../../widgets/common.dart';
import '../../widgets/privacy_link.dart';
import '../../widgets/ui.dart' show errorText;
import '../../app/router.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _username = TextEditingController();
  final _password = TextEditingController();
  final _api = ApiService();
  bool _loading = false;
  bool _showPassword = false;

  @override
  void dispose() {
    _username.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _login() async {
    if (_loading) return; // Enter 를 연달아 눌러도 한 번만
    if (_username.text.trim().isEmpty || _password.text.isEmpty) {
      showSnack(context, '아이디와 비밀번호를 입력해주세요', error: true);
      return;
    }
    setState(() => _loading = true);
    try {
      final res = await _api.login(_username.text.trim(), _password.text);
      await AuthService.saveSession(res['access_token'], Map<String, dynamic>.from(res['user']));
      if (!mounted) return;
      context.read<AppProvider>().clear();
      authState.value = true;
      context.go('/');
    } catch (e) {
      if (mounted) showSnack(context, errorText(e), error: true);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(BillySpace.xxl),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 360),
            child: AutofillGroup(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('Billy', textAlign: TextAlign.center, style: BillyText.display),
                  const SizedBox(height: BillySpace.xxxl),
                  TextField(
                    controller: _username,
                    autocorrect: false,
                    enableSuggestions: false,
                    autofillHints: const [AutofillHints.username],
                    decoration: const InputDecoration(labelText: '아이디'),
                    textInputAction: TextInputAction.next,
                  ),
                  const SizedBox(height: BillySpace.md),
                  TextField(
                    controller: _password,
                    obscureText: !_showPassword,
                    autocorrect: false,
                    enableSuggestions: false,
                    autofillHints: const [AutofillHints.password],
                    decoration: InputDecoration(
                      labelText: '비밀번호',
                      suffixIcon: ExcludeFocus(
                        child: IconButton(
                          tooltip: _showPassword ? '가리기' : '보이기',
                          icon: Icon(_showPassword ? Icons.visibility_off_outlined : Icons.visibility_outlined, size: 20),
                          onPressed: () => setState(() => _showPassword = !_showPassword),
                        ),
                      ),
                    ),
                    onSubmitted: (_) => _login(),
                  ),
                  const SizedBox(height: BillySpace.xl),
                  AsyncButton(label: '로그인', onPressed: _login),
                  const SizedBox(height: BillySpace.md),
                  const PrivacyLink(),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
