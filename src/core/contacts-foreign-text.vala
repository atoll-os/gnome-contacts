/*
 * SPDX-FileCopyrightText: 2026 The Atoll authors
 * SPDX-License-Identifier: GPL-2.0-or-later
 */

/**
 * Text that somebody else wrote, for example in a file that came with a mail.
 */
namespace Contacts.ForeignText {

  /** More than any name, number or address has */
  public const int MAX_LINE = 1000;
  /** More than any note has */
  public const int MAX_TEXT = 100000;

  /**
   * Returns text as a single line, without what nobody can see: control
   * characters and the marks that turn the direction of the text, with which
   * "gpj.exe" can be shown as "exe.jpg". Joiners stay, names and emoji need
   * them.
   */
  public static string clean_line (string? text) {
    return clean (text, MAX_LINE, false).strip ();
  }

  /** The same for a text that can have several lines */
  public static string clean_text (string? text) {
    return clean (text, MAX_TEXT, true);
  }

  private static string clean (string? text, int max_chars, bool keep_lines) {
    if (text == null)
      return "";

    string valid = text.validate () ? text : text.make_valid ();
    var result = new StringBuilder ();
    int n_chars = 0;
    unichar c;
    int i = 0;
    while (valid.get_next_char (ref i, out c)) {
      if (n_chars == max_chars)
        break;
      if (is_direction_mark (c))
        continue;
      if (c == '\n' || c == '\t' || c == 0x2028 || c == 0x2029)
        result.append_unichar (keep_lines ? c : ' ');
      else if (c.iscntrl ())
        continue;
      else
        result.append_unichar (c);
      n_chars++;
    }
    return result.str;
  }

  private static bool is_direction_mark (unichar c) {
    return c == 0x061C || c == 0x200E || c == 0x200F
        || (c >= 0x202A && c <= 0x202E)
        || (c >= 0x2066 && c <= 0x2069)
        || c == 0xFEFF;
  }
}
