import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Persist favorites locally per user using SharedPreferences.
/// Stores two string lists (parts and auctions) keyed by current uid.
class FavoritesService {
  FavoritesService();

  static String _partsKey(String uid) => 'fav_parts:$uid';
  static String _auctionsKey(String uid) => 'fav_auctions:$uid';

  Future<Set<String>> loadPartIds(String uid) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_partsKey(uid));
      if (raw == null || raw.isEmpty) return <String>{};
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        return decoded.whereType<String>().toSet();
      }
      return <String>{};
    } catch (e) {
      debugPrint('FavoritesService.loadPartIds failed: $e');
      return <String>{};
    }
  }

  Future<Set<String>> loadAuctionIds(String uid) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_auctionsKey(uid));
      if (raw == null || raw.isEmpty) return <String>{};
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        return decoded.whereType<String>().toSet();
      }
      return <String>{};
    } catch (e) {
      debugPrint('FavoritesService.loadAuctionIds failed: $e');
      return <String>{};
    }
  }

  Future<void> savePartIds(String uid, Set<String> ids) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_partsKey(uid), jsonEncode(ids.toList()));
    } catch (e) {
      debugPrint('FavoritesService.savePartIds failed: $e');
    }
  }

  Future<void> saveAuctionIds(String uid, Set<String> ids) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_auctionsKey(uid), jsonEncode(ids.toList()));
    } catch (e) {
      debugPrint('FavoritesService.saveAuctionIds failed: $e');
    }
  }
}
