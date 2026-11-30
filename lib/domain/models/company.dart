part of '../models.dart';

class BusinessProfile {
  final String name;
  final String orgNumber;
  final String address;
  const BusinessProfile({this.name = '', this.orgNumber = '', this.address = ''});

  BusinessProfile copyWith({String? name, String? orgNumber, String? address}) =>
      BusinessProfile(
        name: name ?? this.name,
        orgNumber: orgNumber ?? this.orgNumber,
        address: address ?? this.address,
      );
}
