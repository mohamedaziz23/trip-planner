import 'dart:ui' show Color;

// Mirrors of the API enums (trip-planner-api/src/modules/*/*.model.ts)

const tripTypes = ['beach', 'mountain', 'city break', 'road trip', 'camping', 'business', 'pilgrimage'];
const activities = ['hiking', 'swimming', 'diving', 'photography', 'skiing', 'nightlife', 'museums'];
const accommodations = ['hotel', 'hostel', 'apartment', 'tent', 'family'];
const transports = ['plane', 'car', 'train', 'bus'];
const specialNeeds = ['with a baby', 'formal event', 'driving abroad', 'modest dress required'];

const placeCategories = ['sight', 'museum', 'restaurant', 'cafe', 'hotel', 'nature', 'beach', 'shopping', 'nightlife', 'transport', 'other'];
const expenseCategories = ['accommodation', 'transport', 'food', 'activities', 'shopping', 'health', 'other'];
const checklistCategories = ['documents', 'clothing', 'toiletries', 'health', 'electronics', 'gear', 'baby', 'money', 'other'];
const forumCategories = ['destinations', 'budget and tips', 'transport', 'accommodation', 'food', 'safety', 'equipment', 'trip reports'];

class Mood {
  const Mood(this.value, this.label, this.emoji);
  final String value;
  final String label;
  final String emoji;
}

const moods = [
  Mood('amazing', 'Amazing', '🤩'),
  Mood('happy', 'Happy', '😊'),
  Mood('neutral', 'Neutral', '😐'),
  Mood('tired', 'Tired', '😴'),
  Mood('sad', 'Sad', '😢'),
];

String moodEmoji(String value) => moods.firstWhere((m) => m.value == value, orElse: () => moods[1]).emoji;

const currencies = [
  'EUR', 'USD', 'GBP', 'CHF', 'TND', 'MAD', 'DZD', 'EGP', 'TRY', 'AED', 'SAR', 'QAR', 'JPY', 'CNY', 'KRW', 'INR',
  'THB', 'IDR', 'SGD', 'HKD', 'CAD', 'AUD', 'NZD', 'BRL', 'MXN', 'ARS', 'ZAR', 'SEK', 'NOK', 'DKK', 'PLN', 'CZK',
  'HUF', 'RON',
];

/// Day colours for map markers and itinerary (distinct, readable on white).
const dayColors = [
  Color(0xFF0F766E), Color(0xFFB45309), Color(0xFF7C3AED), Color(0xFFBE123C), Color(0xFF1D4ED8),
  Color(0xFF15803D), Color(0xFFA21CAF), Color(0xFFC2410C), Color(0xFF0369A1), Color(0xFF4D7C0F),
];

Color dayColor(int? day) => day == null ? const Color(0xFF6B7280) : dayColors[(day - 1) % dayColors.length];

/// (ISO code, name)
const countries = <(String, String)>[
  ('AR', 'Argentina'), ('AU', 'Australia'), ('AT', 'Austria'), ('BE', 'Belgium'), ('BR', 'Brazil'), ('CA', 'Canada'),
  ('CL', 'Chile'), ('CN', 'China'), ('HR', 'Croatia'), ('CZ', 'Czechia'), ('DK', 'Denmark'), ('DZ', 'Algeria'),
  ('EG', 'Egypt'), ('FI', 'Finland'), ('FR', 'France'), ('DE', 'Germany'), ('GR', 'Greece'), ('HU', 'Hungary'),
  ('IS', 'Iceland'), ('IN', 'India'), ('ID', 'Indonesia'), ('IE', 'Ireland'), ('IT', 'Italy'), ('JP', 'Japan'),
  ('JO', 'Jordan'), ('KE', 'Kenya'), ('KR', 'South Korea'), ('LB', 'Lebanon'), ('MY', 'Malaysia'), ('MV', 'Maldives'),
  ('MT', 'Malta'), ('MX', 'Mexico'), ('MA', 'Morocco'), ('NL', 'Netherlands'), ('NZ', 'New Zealand'), ('NO', 'Norway'),
  ('PE', 'Peru'), ('PH', 'Philippines'), ('PL', 'Poland'), ('PT', 'Portugal'), ('QA', 'Qatar'), ('RO', 'Romania'),
  ('SA', 'Saudi Arabia'), ('SG', 'Singapore'), ('ZA', 'South Africa'), ('ES', 'Spain'), ('SE', 'Sweden'),
  ('CH', 'Switzerland'), ('TH', 'Thailand'), ('TN', 'Tunisia'), ('TR', 'Türkiye'), ('AE', 'United Arab Emirates'),
  ('GB', 'United Kingdom'), ('US', 'United States'), ('VN', 'Vietnam'),
];

String countryName(String? code) {
  if (code == null) return '';
  for (final c in countries) {
    if (c.$1 == code) return c.$2;
  }
  return code;
}
