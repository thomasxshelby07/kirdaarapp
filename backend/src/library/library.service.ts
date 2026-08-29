import { Injectable, NotFoundException } from '@nestjs/common';
import { InjectRepository } from '@nestjs/typeorm';
import { Repository, ILike } from 'typeorm';
import { BookEntity } from '../database/entities/book.entity';
import { ChapterEntity } from '../database/entities/chapter.entity';
import { UserLibraryProgressEntity } from '../database/entities/user-library-progress.entity';

@Injectable()
export class LibraryService {
  constructor(
    @InjectRepository(BookEntity)
    private readonly bookRepository: Repository<BookEntity>,
    @InjectRepository(ChapterEntity)
    private readonly chapterRepository: Repository<ChapterEntity>,
    @InjectRepository(UserLibraryProgressEntity)
    private readonly progressRepository: Repository<UserLibraryProgressEntity>,
  ) {}

  async getCatalog(userId: string) {
    // 1. Continue Reading (Most recently read books in progress)
    const rawProgress = await this.progressRepository.find({
      where: { user_id: userId },
      relations: { book: true },
      order: { last_read_at: 'DESC' },
    });

    const continueReading = rawProgress
      .filter((p) => p.book && p.current_chapter > 0)
      .map((p) => ({
        ...p.book,
        current_chapter: p.current_chapter,
        scroll_position: Number(p.scroll_position),
        last_read_at: p.last_read_at,
        is_saved: p.is_saved,
      }));

    // 2. Saved Books
    const savedBooks = rawProgress
      .filter((p) => p.book && p.is_saved)
      .map((p) => ({
        ...p.book,
        current_chapter: p.current_chapter,
        scroll_position: Number(p.scroll_position),
        last_read_at: p.last_read_at,
        is_saved: true,
      }));

    // 3. Featured Books (Popular / highly rated books / top 10)
    let featuredBooksRaw = await this.bookRepository.find({
      where: { is_featured: true },
      order: { created_at: 'DESC' },
      take: 10,
    });
    if (featuredBooksRaw.length === 0) {
      featuredBooksRaw = await this.bookRepository.find({
        order: { rating: 'DESC', created_at: 'DESC' },
        take: 10,
      });
    }

    // Match featured books with user's saved status
    const progressMap = new Map(rawProgress.map((p) => [p.book_id, p]));
    const featuredBooks = featuredBooksRaw.map((b) => {
      const prog = progressMap.get(b.id);
      return {
        ...b,
        is_saved: prog ? prog.is_saved : false,
        current_chapter: prog ? prog.current_chapter : 1,
        scroll_position: prog ? Number(prog.scroll_position) : 0.0,
      };
    });

    // 4. All Books (All books in catalog)
    const allBooksRaw = await this.bookRepository.find({
      order: { created_at: 'DESC' },
    });
    const allBooks = allBooksRaw.map((b) => {
      const prog = progressMap.get(b.id);
      return {
        ...b,
        is_saved: prog ? prog.is_saved : false,
        current_chapter: prog ? prog.current_chapter : 1,
        scroll_position: prog ? Number(prog.scroll_position) : 0.0,
      };
    });

    return {
      continue_reading: continueReading,
      saved_books: savedBooks,
      featured_books: featuredBooks,
      all_books: allBooks,
    };
  }

  async getBooks(genre?: string, search?: string, userId?: string) {
    const query: any = {};

    if (search) {
      query.title = ILike(`%${search}%`);
    }

    let booksRaw = await this.bookRepository.find({
      where: query,
      order: { created_at: 'DESC' },
    });

    if (genre) {
      const gLower = genre.toLowerCase();
      booksRaw = booksRaw.filter((b) =>
        (b.genres || []).some((g) => g.toLowerCase() === gLower),
      );
    }

    if (userId) {
      const userProgress = await this.progressRepository.find({
        where: { user_id: userId },
      });
      const progressMap = new Map(userProgress.map((p) => [p.book_id, p]));
      return booksRaw.map((b) => {
        const prog = progressMap.get(b.id);
        return {
          ...b,
          is_saved: prog ? prog.is_saved : false,
          current_chapter: prog ? prog.current_chapter : 1,
          scroll_position: prog ? Number(prog.scroll_position) : 0.0,
        };
      });
    }

    return booksRaw.map((b) => ({
      ...b,
      is_saved: false,
      current_chapter: 1,
      scroll_position: 0.0,
    }));
  }

  async getBook(bookId: string, userId?: string) {
    const book = await this.bookRepository.findOne({ where: { id: bookId } });
    if (!book) {
      throw new NotFoundException('Book not found');
    }

    // Fetch chapters list, omitting content field to keep response light
    const chaptersRaw = await this.chapterRepository.find({
      where: { book_id: bookId },
      order: { chapter_number: 'ASC' },
      select: {
        id: true,
        chapter_number: true,
        title: true,
        illustration_url: true,
        created_at: true,
      },
    });

    let isSaved = false;
    let currentChapter = 1;
    let scrollPosition = 0.0;

    if (userId) {
      const prog = await this.progressRepository.findOne({
        where: { user_id: userId, book_id: bookId },
      });
      if (prog) {
        isSaved = prog.is_saved;
        currentChapter = prog.current_chapter;
        scrollPosition = Number(prog.scroll_position);
      }
    }

    return {
      ...book,
      is_saved: isSaved,
      current_chapter: currentChapter,
      scroll_position: scrollPosition,
      chapters: chaptersRaw,
    };
  }

  async getChapter(bookId: string, chapterNumber: number, userId: string) {
    const chapter = await this.chapterRepository.findOne({
      where: { book_id: bookId, chapter_number: chapterNumber },
    });

    if (!chapter) {
      throw new NotFoundException(`Chapter ${chapterNumber} not found`);
    }

    // Upsert reading progress at this chapter
    let prog = await this.progressRepository.findOne({
      where: { user_id: userId, book_id: bookId },
    });

    if (!prog) {
      prog = this.progressRepository.create({
        user_id: userId,
        book_id: bookId,
        current_chapter: chapterNumber,
        scroll_position: 0.0,
      });
    } else {
      prog.current_chapter = chapterNumber;
      prog.last_read_at = new Date();
    }

    await this.progressRepository.save(prog);

    return chapter;
  }

  async saveBook(bookId: string, userId: string, isSaved: boolean) {
    const bookExists = await this.bookRepository.findOne({ where: { id: bookId } });
    if (!bookExists) {
      throw new NotFoundException('Book not found');
    }

    let prog = await this.progressRepository.findOne({
      where: { user_id: userId, book_id: bookId },
    });

    if (!prog) {
      prog = this.progressRepository.create({
        user_id: userId,
        book_id: bookId,
        is_saved: isSaved,
        current_chapter: 1,
        scroll_position: 0.0,
      });
    } else {
      prog.is_saved = isSaved;
      prog.last_read_at = new Date();
    }

    await this.progressRepository.save(prog);
    return { success: true, is_saved: isSaved };
  }

  async saveProgress(
    bookId: string,
    userId: string,
    chapterNumber: number,
    scrollPosition: number,
  ) {
    let prog = await this.progressRepository.findOne({
      where: { user_id: userId, book_id: bookId },
    });

    if (!prog) {
      prog = this.progressRepository.create({
        user_id: userId,
        book_id: bookId,
        current_chapter: chapterNumber,
        scroll_position: scrollPosition,
      });
    } else {
      prog.current_chapter = chapterNumber;
      prog.scroll_position = scrollPosition;
      prog.last_read_at = new Date();
    }

    await this.progressRepository.save(prog);
    return { success: true };
  }
}
