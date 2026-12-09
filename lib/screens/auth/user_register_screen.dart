import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../services/data_service.dart';
import '../../widgets/common_widgets.dart';

/// Figure 17: User registration page.
/// RLQ-001: users can register and access the system immediately.
class UserRegisterScreen extends StatefulWidget {
  const UserRegisterScreen({super.key});

  @override
  State<UserRegisterScreen> createState() => _UserRegisterScreenState();
}

class _UserRegisterScreenState extends State<UserRegisterScreen> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  void _submit() async {
    if (!_formKey.currentState!.validate()) return;
    final data = context.read<DataService>();
    final user = await data.registerUser(
      name: _name.text.trim(),
      email: _email.text.trim(),
      password: _password.text,
    );
    if (user == null && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(data.loginError ?? 'Registration failed')),
      );
      return;
    }
    if (mounted) Navigator.of(context).popUntil((r) => r.isFirst);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('User Registration')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const ScreenTitle(
                  title: 'Create your account',
                  subtitle: 'Fill in your personal information'),
              const SizedBox(height: 24),
              AppTextField(label: 'Full name', controller: _name),
              const SizedBox(height: 14),
              AppTextField(
                  label: 'Email address',
                  controller: _email,
                  keyboardType: TextInputType.emailAddress),
              const SizedBox(height: 14),
              AppTextField(
                  label: 'Password', controller: _password, obscure: true),
              const SizedBox(height: 28),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                    onPressed: _submit, child: const Text('Register')),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
