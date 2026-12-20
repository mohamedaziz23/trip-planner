import 'dotenv/config';

function str(name: string, fallback?: string): string {
  const value = process.env[name];
  if (value !== undefined && value !== '') return value;
  if (fallback !== undefined) return fallback;
  throw new Error(`Missing required environment variable ${name}`);
}

const nodeEnv = str('NODE_ENV', 'development');
// CLIENT_ORIGIN may list several front ends separated by commas; the first one is used in email links.
const clientOrigins = str('CLIENT_ORIGIN', 'http://localhost:3000').split(',').map((s) => s.trim()).filter(Boolean);

export const env = {
  nodeEnv,
  isProd: nodeEnv === 'production',
  port: Number(str('PORT', '4000')),
  apiPublicUrl: str('API_PUBLIC_URL', 'http://localhost:4000'),
  clientOrigin: clientOrigins[0]!,
  clientOrigins,
  trustProxy: Number(str('TRUST_PROXY', '1')),
  mongoUri: str('MONGODB_URI', 'mongodb://127.0.0.1:27017/trip-planner?directConnection=true'),
  jwtAccessSecret: str('JWT_ACCESS_SECRET', nodeEnv === 'production' ? undefined : 'dev-access-secret'),
  jwtRefreshSecret: str('JWT_REFRESH_SECRET', nodeEnv === 'production' ? undefined : 'dev-refresh-secret'),
  accessTokenTtl: str('ACCESS_TOKEN_TTL', '15m'),
  refreshTokenTtlDays: Number(str('REFRESH_TOKEN_TTL_DAYS', '7')),
  cookieSecure: str('COOKIE_SECURE', 'false') === 'true',
  cookieSameSite: str('COOKIE_SAMESITE', 'lax') as 'lax' | 'strict' | 'none',
  cloudinary: {
    cloudName: str('CLOUDINARY_CLOUD_NAME', ''),
    apiKey: str('CLOUDINARY_API_KEY', ''),
    apiSecret: str('CLOUDINARY_API_SECRET', ''),
  },
  vapid: {
    publicKey: str('VAPID_PUBLIC_KEY', ''),
    privateKey: str('VAPID_PRIVATE_KEY', ''),
    subject: str('VAPID_SUBJECT', 'mailto:admin@tripplanner.local'),
  },
  smtp: {
    host: str('SMTP_HOST', ''),
    port: Number(str('SMTP_PORT', '587')),
    user: str('SMTP_USER', ''),
    pass: str('SMTP_PASS', ''),
    from: str('MAIL_FROM', 'Trip Planner <no-reply@tripplanner.local>'),
  },
  // set CAPTCHA_ENABLED=false to switch captchas off (automated tests)
  captchaEnabled: str('CAPTCHA_ENABLED', 'true') !== 'false',
  // journal AI features: GEMINI_API_KEY, or the assistant's AI_API_KEY when AI_PROVIDER is gemini (same Google key)
  geminiApiKey: str('GEMINI_API_KEY', str('AI_PROVIDER', 'gemini').toLowerCase() === 'gemini' ? str('AI_API_KEY', '') : ''),
  geminiModel: str('GEMINI_MODEL', 'gemini-2.5-flash'),
  ratesApiUrl: str('RATES_API_URL', 'https://open.er-api.com/v6/latest'),
  osrmUrl: str('OSRM_URL', 'https://router.project-osrm.org'),
  nominatimUrl: str('NOMINATIM_URL', 'https://nominatim.openstreetmap.org'),
  // OpenStreetMap Overpass (keyless): hotels and other places to stay around a destination
  overpassUrl: str('OVERPASS_URL', 'https://overpass-api.de/api/interpreter'),
  // Trip assistant (LLM). Provider: gemini | groq | openrouter | ollama | openai-compatible
  ai: {
    provider: str('AI_PROVIDER', 'gemini').toLowerCase(),
    apiKey: str('AI_API_KEY', ''),
    model: str('AI_MODEL', ''),
    baseUrl: str('AI_BASE_URL', ''),
  },
};
