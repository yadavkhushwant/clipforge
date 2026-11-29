import 'package:flutter/services.dart';
import 'package:purchases_flutter/purchases_flutter.dart' as rc;

import '../../core/logging/app_logger.dart';

class SubscriptionPackage {
  const SubscriptionPackage({
    required this.id,
    required this.title,
    required this.description,
    required this.priceString,
  });

  final String id;
  final String title;
  final String description;
  final String priceString;
}

class SubscriptionFailure implements Exception {
  const SubscriptionFailure(this.userMessage, {this.isCancelled = false});

  final String userMessage;
  final bool isCancelled;

  @override
  String toString() => 'SubscriptionFailure: $userMessage';
}

/// Abstract subscription repository so RevenueCat can be swapped or mocked.
abstract class SubscriptionRepository {
  Future<void> syncUser(String appUserId);

  Future<List<SubscriptionPackage>> fetchOfferings();

  Future<bool> purchasePackage(SubscriptionPackage pkg);

  Future<bool> restorePurchases();

  Future<bool> hasActivePro();

  Future<void> logOut();
}

class RevenueCatSubscriptionRepository implements SubscriptionRepository {
  RevenueCatSubscriptionRepository({
    required String apiKey,
    this.proEntitlementId = 'pro',
  }) : _apiKey = apiKey;

  final String _apiKey;
  final String proEntitlementId;

  bool _configured = false;
  final Map<String, rc.Package> _packageCache = {};

  Future<void> _ensureConfigured([String? appUserId]) async {
    if (!_configured) {
      final config = rc.PurchasesConfiguration(_apiKey)..appUserID = appUserId;
      await rc.Purchases.configure(config);
      _configured = true;
    } else if (appUserId != null && appUserId.isNotEmpty) {
      await rc.Purchases.logIn(appUserId);
    }
  }

  @override
  Future<void> syncUser(String appUserId) async {
    if (appUserId.isEmpty) {
      return;
    }
    await _ensureConfigured(appUserId);
  }

  @override
  Future<List<SubscriptionPackage>> fetchOfferings() async {
    await _ensureConfigured();
    try {
      final offerings = await rc.Purchases.getOfferings();
      final current = offerings.current;
      if (current == null) {
        return const [];
      }
      _packageCache.clear();
      final list = <SubscriptionPackage>[];
      for (final pkg in current.availablePackages) {
        _packageCache[pkg.identifier] = pkg;
        list.add(
          SubscriptionPackage(
            id: pkg.identifier,
            title: pkg.storeProduct.title,
            description: pkg.storeProduct.description,
            priceString: pkg.storeProduct.priceString,
          ),
        );
      }
      return list;
    } on PlatformException catch (e) {
      throw SubscriptionFailure(
        e.message ?? 'Could not load subscription plans.',
      );
    }
  }

  @override
  Future<bool> purchasePackage(SubscriptionPackage pkg) async {
    await _ensureConfigured();
    final rcPkg = _packageCache[pkg.id];
    if (rcPkg == null) {
      throw const SubscriptionFailure(
        'Selected subscription package is no longer available.',
      );
    }

    try {
      final result = await rc.Purchases.purchase(
        rc.PurchaseParams.package(rcPkg),
      );
      return result.customerInfo.entitlements.active.containsKey(
        proEntitlementId,
      );
    } on PlatformException catch (e) {
      final errorCode = rc.PurchasesErrorHelper.getErrorCode(e);
      AppLogger.warn(
        'Paywall',
        'RevenueCat purchase error code=$errorCode',
        e.message,
      );
      if (errorCode == rc.PurchasesErrorCode.purchaseCancelledError) {
        throw const SubscriptionFailure(
          'Purchase was cancelled.',
          isCancelled: true,
        );
      }
      throw SubscriptionFailure(e.message ?? 'Purchase failed.');
    }
  }

  @override
  Future<bool> restorePurchases() async {
    await _ensureConfigured();
    try {
      final info = await rc.Purchases.restorePurchases();
      return info.entitlements.active.containsKey(proEntitlementId);
    } on PlatformException catch (e) {
      throw SubscriptionFailure(e.message ?? 'Failed to restore purchases.');
    }
  }

  @override
  Future<bool> hasActivePro() async {
    await _ensureConfigured();
    final info = await rc.Purchases.getCustomerInfo();
    return info.entitlements.active.containsKey(proEntitlementId);
  }

  @override
  Future<void> logOut() async {
    if (_configured) {
      await rc.Purchases.logOut();
    }
  }
}

class UnconfiguredSubscriptionRepository implements SubscriptionRepository {
  @override
  Future<void> syncUser(String appUserId) async {}

  @override
  Future<List<SubscriptionPackage>> fetchOfferings() async => const [];

  @override
  Future<bool> purchasePackage(SubscriptionPackage pkg) async {
    throw const SubscriptionFailure(
      'RevenueCat API keys are not configured in .env yet.',
    );
  }

  @override
  Future<bool> restorePurchases() async {
    throw const SubscriptionFailure(
      'RevenueCat API keys are not configured in .env yet.',
    );
  }

  @override
  Future<bool> hasActivePro() async => false;

  @override
  Future<void> logOut() async {}
}
