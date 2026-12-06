import 'package:flutter/material.dart';
import 'package:pillnote/app/app_services.dart';
import 'package:pillnote/screen/main.dart';
import 'package:pillnote/screen/register/verification.dart';
import 'package:pillnote/services/api_client.dart';
import 'package:pillnote/widgets/custom_text_field.dart';
import 'package:pillnote/widgets/auth_layout.dart';
import 'package:pillnote/widgets/auth_step_route.dart';
import 'package:pillnote/widgets/common/adaptive.dart';
import 'package:pillnote/widgets/common/app_snack_bar.dart';

class Register extends StatefulWidget {
  const Register({super.key, this.apiClient});

  final ApiClient? apiClient;

  @override
  State<Register> createState() => _RegisterState();
}

class _RegisterState extends State<Register>
    with SingleTickerProviderStateMixin {
  final emailController = TextEditingController();
  late final _contentVisibility = AnimationController(
    vsync: this,
    value: 1,
    duration: const Duration(milliseconds: 140),
  );
  bool _isLoading = false;
  bool _isLeaving = false;
  bool _isStartingGuest = false;
  String? _emailError;
  bool _messengerInitialized = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_messengerInitialized) return;
    _messengerInitialized = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !_isLeaving) _clearSnackBars();
    });
  }

  void _clearSnackBars() {
    final messenger = ScaffoldMessenger.of(context);
    messenger.clearSnackBars();
    messenger.removeCurrentSnackBar();
  }

  Future<void> _handleRegister() async {
    if (_isLeaving || _isLoading || _isStartingGuest) return;
    final requestedText = emailController.text;
    final email = emailController.text.trim().toLowerCase();
    if (!RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(email)) {
      setState(() => _emailError = '올바른 이메일 주소를 입력해 주세요.');
      return;
    }

    setState(() {
      _emailError = null;
      _isLoading = true;
    });
    try {
      final debugCode = await (widget.apiClient ?? ApiClient.instance)
          .startEmailLogin(email);
      if (!mounted || _isLeaving) return;
      final animate = !MediaQuery.disableAnimationsOf(context);
      if (animate) {
        await _contentVisibility.reverse().orCancel;
        if (!mounted || _isLeaving) return;
      }
      await Navigator.push(
        context,
        AuthStepRoute(
          animate: animate,
          builder: (context) => Verification(
            email: email,
            debugCode: debugCode,
            resendCooldownSeconds: (widget.apiClient ?? ApiClient.instance)
                .emailResendCooldownSeconds,
            apiClient: widget.apiClient,
            onReturn: _revealEmail,
          ),
        ),
      );
    } on TickerCanceled {
      return;
    } on ApiException catch (error) {
      if (mounted && !_isLeaving && emailController.text == requestedText) {
        setState(() => _emailError = error.message);
      }
    } catch (_) {
      if (mounted && !_isLeaving && emailController.text == requestedText) {
        setState(() => _emailError = '서버에 연결하지 못했어요. 다시 시도해 주세요.');
      }
    } finally {
      _revealEmail();
    }
  }

  void _revealEmail() {
    if (!mounted || _isLeaving) return;
    _clearSnackBars();
    setState(() => _isLoading = false);
    if (MediaQuery.disableAnimationsOf(context)) {
      _contentVisibility.value = 1;
    } else if (_contentVisibility.value < 1 &&
        !_contentVisibility.isAnimating) {
      _contentVisibility.animateTo(
        1,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOutCubic,
      );
    }
  }

  void _returnToPrevious() {
    if (_isLeaving || !Navigator.canPop(context)) return;
    setState(() => _isLeaving = true);
    FocusScope.of(context).unfocus();
    Navigator.pop(context);
  }

  Future<void> _startWithoutLogin() async {
    if (_isStartingGuest || _isLoading || _isLeaving) return;
    setState(() => _isStartingGuest = true);
    try {
      await AppServices.instance.setOnboardingCompleted(true);
      if (!mounted) return;
      Navigator.pushAndRemoveUntil(
        context,
        MaterialPageRoute<void>(builder: (context) => const Main()),
        (route) => false,
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showAppSnackBar('시작하지 못했어요. 다시 시도해 주세요.', error: true);
      }
    } finally {
      if (mounted) setState(() => _isStartingGuest = false);
    }
  }

  @override
  void dispose() {
    emailController.dispose();
    _contentVisibility.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PopScope(
    onPopInvokedWithResult: (didPop, result) {
      if (didPop) _isLeaving = true;
    },
    child: AuthLayout(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        leading: IconButton(
          tooltip: '뒤로',
          onPressed: _isLeaving || !Navigator.canPop(context)
              ? null
              : _returnToPrevious,
          icon: const Icon(Icons.arrow_back_ios_new, size: 20),
        ),
      ),
      title: '로그인',
      description: '이메일로 로그인하고\n복약 기록을 이어서 관리해요.',
      contentAnimation: _contentVisibility,
      fields: [
        AutofillGroup(
          child: CustomTextField(
            label: '이메일 주소',
            hint: 'example@email.com',
            keyboardType: TextInputType.emailAddress,
            controller: emailController,
            enabled: !_isLoading && !_isLeaving && !_isStartingGuest,
            errorText: _emailError,
            onChanged: (_) {
              if (_emailError != null) setState(() => _emailError = null);
            },
            autofillHints: const [AutofillHints.email],
            textInputAction: TextInputAction.done,
            onSubmitted: (_) {
              if (!_isLoading) _handleRegister();
            },
          ),
        ),
      ],
      actions: [
        FilledButton(
          onPressed: _isLoading || _isLeaving || _isStartingGuest
              ? null
              : _handleRegister,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (_isLoading) ...[
                const AdaptiveSpinner(
                  size: 22,
                  color: Colors.white,
                  semanticsLabel: '인증번호 요청 중',
                ),
                const SizedBox(width: 12),
              ],
              const Flexible(child: Text('인증번호 받기')),
            ],
          ),
        ),
        const SizedBox(height: 12),
        TextButton(
          onPressed: _isLeaving || _isLoading || _isStartingGuest
              ? null
              : _startWithoutLogin,
          child: const Text('로그인 없이 시작하기'),
        ),
      ],
    ),
  );
}
