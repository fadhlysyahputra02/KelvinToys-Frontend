import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_failure.dart';
import '../../auth/presentation/auth_controller.dart';
import '../data/customers_repository.dart';
import '../domain/customer.dart';

sealed class CustomerDetailState {
  const CustomerDetailState();
}

final class CustomerDetailLoading extends CustomerDetailState {
  const CustomerDetailLoading();
}

final class CustomerDetailLoaded extends CustomerDetailState {
  const CustomerDetailLoaded(this.customer);

  final Customer customer;
}

final class CustomerDetailError extends CustomerDetailState {
  const CustomerDetailError(this.failure);

  final ApiFailure failure;
}

class CustomerDetailController extends Notifier<CustomerDetailState> {
  int _requestSequence = 0;

  @override
  CustomerDetailState build() {
    ref.watch(
      authControllerProvider.select(
        (s) => s is AuthAuthenticated ? (s.user.id, s.user.role) : null,
      ),
    );
    _requestSequence++;
    return const CustomerDetailLoading();
  }

  Future<void> loadDetail(int customerId) async {
    final authState = ref.read(authControllerProvider);
    if (authState is! AuthAuthenticated) return;

    final requestId = ++_requestSequence;
    final requestedUserId = authState.user.id;
    state = const CustomerDetailLoading();

    try {
      final customer = await ref
          .read(customersRepositoryProvider)
          .fetchCustomerDetail(customerId);
      if (_isStale(requestId, requestedUserId)) return;
      state = CustomerDetailLoaded(customer);
    } on ApiFailure catch (failure) {
      if (_isStale(requestId, requestedUserId)) return;
      state = CustomerDetailError(failure);
    } catch (_) {
      if (_isStale(requestId, requestedUserId)) return;
      state = const CustomerDetailError(
        InvalidResponseFormatFailure(message: 'Gagal memuat detail pelanggan.'),
      );
    }
  }

  void applyUpdatedCustomer(Customer customer) {
    if (ref.read(authControllerProvider) is! AuthAuthenticated) return;
    state = CustomerDetailLoaded(customer);
  }

  bool _isStale(int requestId, int requestedUserId) {
    if (requestId != _requestSequence) return true;
    final currentAuth = ref.read(authControllerProvider);
    if (currentAuth is! AuthAuthenticated) return true;
    return currentAuth.user.id != requestedUserId;
  }
}

final customerDetailControllerProvider =
    NotifierProvider<CustomerDetailController, CustomerDetailState>(
      CustomerDetailController.new,
    );
