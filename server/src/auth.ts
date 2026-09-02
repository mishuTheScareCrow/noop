import { createRemoteJWKSet, jwtVerify, SignJWT } from "jose";

const appleJWKS = createRemoteJWKSet(new URL("https://appleid.apple.com/auth/keys"));

export async function verifyAppleIdentityToken(identityToken: string): Promise<string> {
  const clientId = process.env.APPLE_CLIENT_ID;
  if (!clientId) throw new Error("APPLE_CLIENT_ID is not set");
  const { payload } = await jwtVerify(identityToken, appleJWKS, {
    issuer: "https://appleid.apple.com",
    audience: clientId,
  });
  if (!payload.sub) throw new Error("Apple token missing sub");
  return String(payload.sub);
}

export async function issueAppJWT(userId: string): Promise<string> {
  const secret = process.env.JWT_SECRET;
  if (!secret) throw new Error("JWT_SECRET is not set");
  return new SignJWT({ sub: userId })
    .setProtectedHeader({ alg: "HS256" })
    .setIssuedAt()
    .setExpirationTime("30d")
    .sign(new TextEncoder().encode(secret));
}

export async function verifyAppJWT(token: string): Promise<string> {
  const secret = process.env.JWT_SECRET;
  if (!secret) throw new Error("JWT_SECRET is not set");
  const { payload } = await jwtVerify(token, new TextEncoder().encode(secret));
  if (!payload.sub) throw new Error("token missing sub");
  return String(payload.sub);
}
