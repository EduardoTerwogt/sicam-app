#!/usr/bin/env swift
// Lee una clave privada de Sparkle e imprime la pública.
import CryptoKit
import Foundation
let texto = readLine() ?? ""
let clave = try Curve25519.Signing.PrivateKey(rawRepresentation: Data(base64Encoded: texto)!)
print(clave.publicKey.rawRepresentation.base64EncodedString())
