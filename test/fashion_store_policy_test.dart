import 'package:flutter_test/flutter_test.dart';
import 'package:suisakhi/models/store_product.dart';

StoreProduct _product({bool enabled = true, String orderMode = 'enquiry'}) =>
    StoreProduct(
      productId: 'product-1',
      partnerAccountId: 'account-1',
      partnerProfileId: 'profile-1',
      partnerType: 'brand',
      sellerName: 'NAQSH',
      name: 'Cotton suit',
      description: 'Ready to wear',
      categoryCode: StoreProductCategory.readyToWear.code,
      subcategory: 'Suits',
      priceInr: 450,
      stockQuantity: 5,
      status: 'published',
      fashionStoreEnabled: enabled,
      fashionStoreOrderMode: orderMode,
    );

void main() {
  group('Fashion Store partner policy', () {
    test('legacy listings stay visible and enquiry-only by default', () {
      final product = _product();

      expect(product.visibleInFashionStore, isTrue);
      expect(product.allowsDirectOrder, isFalse);
      expect(product.toFields()['fashionStoreOrderMode'], 'enquiry');
    });

    test(
      'Admin direct-order policy enables ordering for a visible listing',
      () {
        final product = _product(orderMode: 'direct_order');

        expect(product.visibleInFashionStore, isTrue);
        expect(product.allowsDirectOrder, isTrue);
      },
    );

    test('disabling a partner hides listings and blocks direct orders', () {
      final product = _product(enabled: false, orderMode: 'direct_order');

      expect(product.visibleInFashionStore, isFalse);
      expect(product.allowsDirectOrder, isFalse);
    });
  });
}
