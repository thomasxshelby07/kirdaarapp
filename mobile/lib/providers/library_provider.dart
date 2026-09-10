import 'package:flutter/material.dart';
import '../models/book.dart';
import '../services/api_service.dart';
import '../utils/friendly_error.dart';
import 'auth_provider.dart';

class LibraryProvider with ChangeNotifier {
  List<Book> _continueReading = [];
  List<Book> _savedBooks = [];
  List<Book> _featuredBooks = [];
  List<Book> _allBooks = [];
  bool _isLoading = false;
  String? _errorMessage;

  List<Book> get continueReading => _continueReading;
  List<Book> get savedBooks => _savedBooks;
  List<Book> get featuredBooks => _featuredBooks;
  List<Book> get allBooks => _allBooks;
  bool get isLoading => _isLoading;
  String? get errorMessage => _errorMessage;

  Future<void> fetchCatalog(AuthProvider auth) async {
    final token = await auth.getValidAccessToken();
    if (token == null) return;

    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      final res = await ApiService.getLibraryCatalog(token);
      
      final crList = res['continue_reading'] as List?;
      final savedList = res['saved_books'] as List?;
      final featList = res['featured_books'] as List?;
      final allList = res['all_books'] as List?;

      _continueReading = crList != null ? crList.map((item) => Book.fromJson(item)).toList() : [];
      _savedBooks = savedList != null ? savedList.map((item) => Book.fromJson(item)).toList() : [];
      _featuredBooks = featList != null ? featList.map((item) => Book.fromJson(item)).toList() : [];
      _allBooks = allList != null ? allList.map((item) => Book.fromJson(item)).toList() : [];
      _errorMessage = null;
    } catch (e) {
      debugPrint('Error fetching library catalog: $e');
      _errorMessage = friendlyErrorMessage(e, action: 'the library catalog');
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<Book?> fetchBookDetail(AuthProvider auth, String bookId) async {
    final token = await auth.getValidAccessToken();
    if (token == null) return null;

    try {
      final res = await ApiService.getBookDetail(token, bookId);
      final book = Book.fromJson(res);
      
      // Update in local caches if exists
      _updateBookInCaches(book);
      return book;
    } catch (e) {
      debugPrint('Error fetching book detail: $e');
      return null;
    }
  }

  Future<Chapter?> fetchChapter(AuthProvider auth, String bookId, int chapterNumber) async {
    final token = await auth.getValidAccessToken();
    if (token == null) return null;

    try {
      final res = await ApiService.getChapterContent(token, bookId, chapterNumber);
      return Chapter.fromJson(res);
    } catch (e) {
      debugPrint('Error fetching chapter content: $e');
      return null;
    }
  }

  Future<void> toggleSaveBook(AuthProvider auth, Book book) async {
    final token = await auth.getValidAccessToken();
    if (token == null) return;

    final newSaveStatus = !book.isSaved;
    final updatedBook = book.copyWith(isSaved: newSaveStatus);
    
    // Optimistic local state update
    _updateBookInCaches(updatedBook);
    if (newSaveStatus) {
      if (!_savedBooks.any((b) => b.id == book.id)) {
        _savedBooks.add(updatedBook);
      }
    } else {
      _savedBooks.removeWhere((b) => b.id == book.id);
    }
    notifyListeners();

    try {
      await ApiService.toggleSavedBook(token, book.id, newSaveStatus);
    } catch (e) {
      debugPrint('Failed to sync save status with server: $e');
      // Revert status on failure
      _updateBookInCaches(book);
      if (newSaveStatus) {
        _savedBooks.removeWhere((b) => b.id == book.id);
      } else {
        if (!_savedBooks.any((b) => b.id == book.id)) {
          _savedBooks.add(book);
        }
      }
      notifyListeners();
    }
  }

  Future<void> saveProgress(
    AuthProvider auth,
    String bookId,
    int currentChapter,
    double scrollPosition,
  ) async {
    final token = await auth.getValidAccessToken();
    if (token == null) return;

    // Locally find the book and update its position
    final bookIndex = _allBooks.indexWhere((b) => b.id == bookId);
    if (bookIndex != -1) {
      final oldBook = _allBooks[bookIndex];
      final updatedBook = oldBook.copyWith(
        currentChapter: currentChapter,
        scrollPosition: scrollPosition,
      );
      _updateBookInCaches(updatedBook);
      
      // If it's not already in the continueReading list, prepend it
      if (!_continueReading.any((b) => b.id == bookId)) {
        _continueReading.insert(0, updatedBook);
      }
      notifyListeners();
    }

    try {
      await ApiService.saveReadingProgress(token, bookId, currentChapter, scrollPosition);
    } catch (e) {
      debugPrint('Failed to save reading progress: $e');
    }
  }

  void clearUserData() {
    _continueReading.clear();
    _savedBooks.clear();
    _errorMessage = null;
    notifyListeners();
  }

  void _updateBookInCaches(Book book) {
    int idx = _allBooks.indexWhere((b) => b.id == book.id);
    if (idx != -1) _allBooks[idx] = book;

    idx = _continueReading.indexWhere((b) => b.id == book.id);
    if (idx != -1) _continueReading[idx] = book;

    idx = _savedBooks.indexWhere((b) => b.id == book.id);
    if (idx != -1) _savedBooks[idx] = book;

    idx = _featuredBooks.indexWhere((b) => b.id == book.id);
    if (idx != -1) _featuredBooks[idx] = book;
  }
}
