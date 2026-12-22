part of '../models.dart';

class BusinessProfile {
  final String name;
  final String orgNumber;
  /// The street address.
  final String address;
  final String postCode;
  final String city;
  final String email;
  const BusinessProfile({this.name = '', this.orgNumber = '', this.address = '', this.postCode = '', this.city = '', this.email = ''});

  BusinessProfile copyWith({String? name, String? orgNumber, String? address, String? postCode, String? city, String? email}) =>
      BusinessProfile(
        name: name ?? this.name,
        orgNumber: orgNumber ?? this.orgNumber,
        address: address ?? this.address,
        postCode: postCode ?? this.postCode,
        city: city ?? this.city,
        email: email ?? this.email,
      );

  /// "123 45 Skattstad", or what there is of it.
  String get postLine => [postCode.trim(), city.trim()].where((x) => x.isNotEmpty).join(' ');

  /// The whole address on one line.
  String get addressLine => [address.trim(), postLine].where((x) => x.isNotEmpty).join(', ');
}
