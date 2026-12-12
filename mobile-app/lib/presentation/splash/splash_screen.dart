import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../application/app_services.dart';
import '../app.dart';
import '../theme.dart';
import '../widgets/logo.dart';
import 'splash_cubit.dart';

class SplashScreen extends StatelessWidget {
  const SplashScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (ctx) => SplashCubit(ctx.read<AppServices>())..init(),
      child: BlocConsumer<SplashCubit, SplashState>(
        listener: (context, state) {
          final route = switch (state) {
            SplashState.goHome => Routes.home,
            SplashState.goOnboarding => Routes.onboarding,
            _ => null,
          };
          if (route != null) {
            Navigator.of(context).pushReplacementNamed(route);
          }
        },
        builder: (context, state) {
          final text = Theme.of(context).textTheme;
          return Scaffold(
            backgroundColor: AppColors.ink,
            body: SafeArea(
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const LogoMark(size: 96),
                    const SizedBox(height: 20),
                    Text(
                      'SafeDrive',
                      style: text.displaySmall?.copyWith(
                        color: Colors.white,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Intelligent Vehicle Safety System',
                      style: text.titleMedium?.copyWith(
                        color: Colors.white.withValues(alpha: 0.75),
                      ),
                    ),
                    const SizedBox(height: 40),
                    if (state == SplashState.failed)
                      FilledButton.tonal(
                        onPressed: () => context.read<SplashCubit>().init(),
                        child: const Text('Could not start — retry'),
                      )
                    else
                      const SizedBox(
                        width: 26,
                        height: 26,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.5,
                          color: AppColors.brand,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
