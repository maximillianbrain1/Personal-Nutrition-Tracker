import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:pointycastle/export.dart';

Uint8List deriveCosoriKey(int sharedSecret, Uint8List addressBytes) {
  if (addressBytes.length != 6) {
    throw ArgumentError('Expected six address bytes');
  }
  final digest = sha256.convert([
    ...ascii.encode('$sharedSecret,'),
    ...addressBytes,
  ]);
  return Uint8List.fromList(digest.bytes.take(16).toList());
}

Uint8List encryptCosori(Uint8List key, Uint8List iv, Uint8List plaintext) {
  final cipher = PaddedBlockCipherImpl(
    PKCS7Padding(),
    CBCBlockCipher(AESEngine()),
  );
  cipher.init(
    true,
    PaddedBlockCipherParameters(ParametersWithIV(KeyParameter(key), iv), null),
  );
  return cipher.process(plaintext);
}

Uint8List decryptCosori(Uint8List key, Uint8List iv, Uint8List ciphertext) {
  if (ciphertext.isEmpty || ciphertext.length % 16 != 0) {
    throw const FormatException('Invalid COSORI AES ciphertext length');
  }
  final cipher = PaddedBlockCipherImpl(
    PKCS7Padding(),
    CBCBlockCipher(AESEngine()),
  );
  cipher.init(
    false,
    PaddedBlockCipherParameters(ParametersWithIV(KeyParameter(key), iv), null),
  );
  try {
    return cipher.process(ciphertext);
  } on ArgumentError catch (error) {
    throw FormatException('Invalid COSORI AES padding', error);
  }
}

int modularPower(int base, int exponent, int modulus) {
  var result = 1;
  var value = base % modulus;
  var power = exponent;
  while (power > 0) {
    if (power.isOdd) result = (result * value) % modulus;
    value = (value * value) % modulus;
    power >>= 1;
  }
  return result;
}
