import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers/app_providers.dart';
import 'subscription_repository.dart';

final subscriptionRepositoryProvider = Provider<SubscriptionRepository>((ref) {
  final env = ref.watch(appEnvProvider);
  if (!env.hasRevenueCatConfig(defaultTargetPlatform)) {
    return UnconfiguredSubscriptionRepository();
  }
  return RevenueCatSubscriptionRepository(
    apiKey: env.revenueCatKeyForPlatform(defaultTargetPlatform),
  );
});

class PaywallState {
  const PaywallState({
    this.isLoading = false,
    this.isProcessing = false,
    this.packages = const [],
    this.selectedPackageIndex = 0,
    this.statusMessage,
    this.errorMessage,
  });

  final bool isLoading;
  final bool isProcessing;
  final List<SubscriptionPackage> packages;
  final int selectedPackageIndex;
  final String? statusMessage;
  final String? errorMessage;

  SubscriptionPackage? get selectedPackage =>
      packages.isNotEmpty &&
          selectedPackageIndex >= 0 &&
          selectedPackageIndex < packages.length
      ? packages[selectedPackageIndex]
      : null;

  PaywallState copyWith({
    bool? isLoading,
    bool? isProcessing,
    List<SubscriptionPackage>? packages,
    int? selectedPackageIndex,
    String? statusMessage,
    bool clearStatus = false,
    String? errorMessage,
    bool clearError = false,
  }) {
    return PaywallState(
      isLoading: isLoading ?? this.isLoading,
      isProcessing: isProcessing ?? this.isProcessing,
      packages: packages ?? this.packages,
      selectedPackageIndex: selectedPackageIndex ?? this.selectedPackageIndex,
      statusMessage: clearStatus ? null : (statusMessage ?? this.statusMessage),
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }
}

class PaywallController extends Notifier<PaywallState> {
  @override
  PaywallState build() {
    Future.microtask(loadOfferings);
    return const PaywallState(isLoading: true);
  }

  Future<void> loadOfferings() async {
    state = state.copyWith(isLoading: true, clearError: true);
    try {
      final user = ref.read(authRepositoryProvider).currentUser;
      final repo = ref.read(subscriptionRepositoryProvider);
      if (user != null) {
        await repo.syncUser(user.id);
      }
      final packages = await repo.fetchOfferings();
      state = state.copyWith(
        isLoading: false,
        packages: packages,
        selectedPackageIndex: 0,
      );
    } on SubscriptionFailure catch (e) {
      state = state.copyWith(isLoading: false, errorMessage: e.userMessage);
    } catch (_) {
      state = state.copyWith(
        isLoading: false,
        errorMessage: 'Unable to load Pro plans right now.',
      );
    }
  }

  void selectPackage(int index) {
    state = state.copyWith(selectedPackageIndex: index, clearError: true);
  }

  Future<void> purchaseSelected() async {
    final pkg = state.selectedPackage;
    if (pkg == null || state.isProcessing) {
      return;
    }

    state = state.copyWith(
      isProcessing: true,
      clearError: true,
      clearStatus: true,
    );

    try {
      final active = await ref
          .read(subscriptionRepositoryProvider)
          .purchasePackage(pkg);
      await ref.read(entitlementProvider.notifier).refresh();
      state = state.copyWith(
        isProcessing: false,
        statusMessage: active
            ? 'Pro unlocked! Synced with your account.'
            : 'Purchase submitted. Syncing entitlement...',
      );
    } on SubscriptionFailure catch (e) {
      state = state.copyWith(
        isProcessing: false,
        errorMessage: e.isCancelled ? null : e.userMessage,
      );
    }
  }

  Future<void> restorePurchases() async {
    if (state.isProcessing) {
      return;
    }
    state = state.copyWith(
      isProcessing: true,
      clearError: true,
      clearStatus: true,
    );
    try {
      final active = await ref
          .read(subscriptionRepositoryProvider)
          .restorePurchases();
      await ref.read(entitlementProvider.notifier).refresh();
      state = state.copyWith(
        isProcessing: false,
        statusMessage: active
            ? 'Pro subscription restored.'
            : 'No active Pro subscription found to restore.',
      );
    } on SubscriptionFailure catch (e) {
      state = state.copyWith(isProcessing: false, errorMessage: e.userMessage);
    }
  }
}

final paywallControllerProvider =
    NotifierProvider<PaywallController, PaywallState>(PaywallController.new);
