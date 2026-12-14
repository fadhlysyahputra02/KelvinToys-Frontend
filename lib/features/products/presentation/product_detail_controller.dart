import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_failure.dart';
import '../../auth/presentation/auth_controller.dart';
import '../data/products_repository.dart';
import '../domain/product.dart';

sealed class ProductDetailState {
  const ProductDetailState();
}

final class ProductDetailLoading extends ProductDetailState {
  const ProductDetailLoading();
}

final class ProductDetailLoaded extends ProductDetailState {
  const ProductDetailLoaded(this.product);

  final Product product;
}

final class ProductDetailError extends ProductDetailState {
  const ProductDetailError(this.failure);

  final ApiFailure failure;
}

class ProductDetailController extends Notifier<ProductDetailState> {
  int _requestSequence = 0;

  @override
  ProductDetailState build() {
    ref.watch(
      authControllerProvider.select(
        (s) => s is AuthAuthenticated ? (s.user.id, s.user.role) : null,
      ),
    );
    _requestSequence++;
    return const ProductDetailLoading();
  }

  Future<void> loadDetail(int productId) async {
    final authState = ref.read(authControllerProvider);
    if (authState is! AuthAuthenticated) return;

    final requestId = ++_requestSequence;
    final requestedUserId = authState.user.id;
    state = const ProductDetailLoading();

    try {
      final product = await ref
          .read(productsRepositoryProvider)
          .fetchProductDetail(productId);
      if (_isStale(requestId, requestedUserId)) return;
      state = ProductDetailLoaded(product);
    } on ApiFailure catch (failure) {
      if (_isStale(requestId, requestedUserId)) return;
      state = ProductDetailError(failure);
    } catch (_) {
      if (_isStale(requestId, requestedUserId)) return;
      state = const ProductDetailError(
        InvalidResponseFormatFailure(message: 'Gagal memuat detail barang.'),
      );
    }
  }

  void applyUpdatedProduct(Product product) {
    if (ref.read(authControllerProvider) is! AuthAuthenticated) return;
    state = ProductDetailLoaded(product);
  }

  bool _isStale(int requestId, int requestedUserId) {
    if (requestId != _requestSequence) return true;
    final currentAuth = ref.read(authControllerProvider);
    if (currentAuth is! AuthAuthenticated) return true;
    return currentAuth.user.id != requestedUserId;
  }
}

final productDetailControllerProvider =
    NotifierProvider<ProductDetailController, ProductDetailState>(
      ProductDetailController.new,
    );
