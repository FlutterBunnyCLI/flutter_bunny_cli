import 'package:mason_logger/mason_logger.dart';
import 'package:universal_io/io.dart';

/// Arrow-key menus for `create`.
///
/// mason_logger's `chooseOne`/`chooseAny` redraw by restoring a saved cursor
/// position. When the menu is drawn near the bottom of the terminal it
/// scrolls the screen, the saved position goes stale, and every arrow press
/// prints the menu again below the old one. These redraw by moving up the
/// number of lines last drawn (which survives scrolling) and cut lines to
/// the terminal width so nothing wraps.
class TerminalPrompts {
  TerminalPrompts(this._logger, {Stdin? input, Stdout? output})
      : _stdin = input ?? stdin,
        _stdout = output ?? stdout;

  final Logger _logger;
  final Stdin _stdin;
  final Stdout _stdout;

  /// Single choice; returns the selected item.
  T chooseOne<T extends Object>(
    String message, {
    required List<T> choices,
    T? defaultValue,
    String Function(T)? display,
  }) {
    if (!_stdout.hasTerminal || !_stdin.hasTerminal) {
      return _logger.chooseOne(
        message,
        choices: choices,
        defaultValue: defaultValue,
        display: display,
      );
    }
    final show = display ?? (T value) => '$value';
    var index = defaultValue == null ? 0 : choices.indexOf(defaultValue);
    if (index < 0) index = 0;

    final result = _run<T>(
      message,
      render: () => [
        for (var i = 0; i < choices.length; i++)
          i == index
              ? '${green.wrap('❯')} ${lightCyan.wrap('◉')}  ${lightCyan.wrap(show(choices[i]))}'
              : '  ◯  ${show(choices[i])}',
      ],
      onKey: (key) {
        switch (key) {
          case _Key.up:
            index = (index - 1) % choices.length;
          case _Key.down:
            index = (index + 1) % choices.length;
          case _Key.enter || _Key.space:
            return [choices[index]];
          case _Key.other:
            break;
        }
        return null;
      },
    );
    _logger.info('$message ${styleDim.wrap(lightCyan.wrap(show(result.single)))}');
    return result.single;
  }

  /// Multiple choice (Space toggles, Enter confirms); returns the selected
  /// items in [choices] order.
  List<T> chooseAny<T extends Object>(
    String message, {
    required List<T> choices,
    List<T> defaultValues = const [],
    String Function(T)? display,
  }) {
    if (!_stdout.hasTerminal || !_stdin.hasTerminal) {
      return _logger.chooseAny(
        message,
        choices: choices,
        defaultValues: defaultValues,
        display: display,
      );
    }
    final show = display ?? (T value) => '$value';
    final selected = {for (final value in defaultValues) choices.indexOf(value)}
      ..remove(-1);
    var index = 0;

    final result = _run<T>(
      message,
      render: () => [
        for (var i = 0; i < choices.length; i++)
          '${i == index ? green.wrap('❯') : ' '} '
              '${selected.contains(i) ? lightCyan.wrap('◉') : '◯'}  '
              '${i == index ? lightCyan.wrap(show(choices[i])) : show(choices[i])}',
      ],
      onKey: (key) {
        switch (key) {
          case _Key.up:
            index = (index - 1) % choices.length;
          case _Key.down:
            index = (index + 1) % choices.length;
          case _Key.space:
            if (!selected.remove(index)) selected.add(index);
          case _Key.enter:
            return [
              for (var i = 0; i < choices.length; i++)
                if (selected.contains(i)) choices[i],
            ];
          case _Key.other:
            break;
        }
        return null;
      },
    );
    _logger.info(
      '$message ${styleDim.wrap(lightCyan.wrap(result.map(show).join(', ')))}',
    );
    return result;
  }

  List<T> _run<T>(
    String message, {
    required List<String> Function() render,
    required List<T>? Function(_Key key) onKey,
  }) {
    var drawn = 0;
    void draw() {
      final width = _stdout.terminalColumns;
      final lines = [message, ...render()].map((l) => _fit(l, width)).toList();
      if (drawn > 0) {
        // Back to the first line of the previous drawing, then clear down.
        _stdout.write('\r${drawn > 1 ? '\x1b[${drawn - 1}A' : ''}\x1b[J');
      }
      _stdout.write(lines.join('\n'));
      drawn = lines.length;
    }

    _stdout.write('\x1b[?25l'); // hide cursor
    _stdin
      ..echoMode = false
      ..lineMode = false;
    try {
      draw();
      while (true) {
        final result = onKey(_readKey());
        if (result != null) return result;
        draw();
      }
    } finally {
      _stdin
        ..lineMode = true
        ..echoMode = true;
      // Remove the menu; the caller prints the answer in its place.
      _stdout.write(
        '\r${drawn > 1 ? '\x1b[${drawn - 1}A' : ''}\x1b[J\x1b[?25h',
      );
    }
  }

  _Key _readKey() {
    final byte = _stdin.readByteSync();
    switch (byte) {
      case 3: // Ctrl-C
        _stdin
          ..lineMode = true
          ..echoMode = true;
        _stdout.write('\x1b[?25h\n');
        exit(130);
      case 10 || 13:
        return _Key.enter;
      case 32:
        return _Key.space;
      case 0x6B: // k
        return _Key.up;
      case 0x6A: // j
        return _Key.down;
      case 27: // ESC [ A / ESC O A
        final next = _stdin.readByteSync();
        if (next != 0x5B && next != 0x4F) return _Key.other;
        return switch (_stdin.readByteSync()) {
          0x41 => _Key.up,
          0x42 => _Key.down,
          _ => _Key.other,
        };
      case 0 || 0xE0: // Windows console arrow prefix
        return switch (_stdin.readByteSync()) {
          0x48 => _Key.up,
          0x50 => _Key.down,
          _ => _Key.other,
        };
      default:
        return _Key.other;
    }
  }
}

enum _Key { up, down, enter, space, other }

final _ansi = RegExp(r'\x1b\[[0-9;]*m');

/// Cuts [line] to [width] visible columns, keeping its colour codes.
String fitToWidth(String line, int width) => _fit(line, width);

String _fit(String line, int width) {
  final max = width - 1;
  if (max <= 0 || line.replaceAll(_ansi, '').runes.length <= max) return line;
  final out = StringBuffer();
  var visible = 0;
  var i = 0;
  while (i < line.length && visible < max - 1) {
    final match = _ansi.matchAsPrefix(line, i);
    if (match != null) {
      out.write(match[0]);
      i = match.end;
      continue;
    }
    final rune = line.runes.elementAt(line.substring(0, i).runes.length);
    out.writeCharCode(rune);
    i += rune > 0xFFFF ? 2 : 1;
    visible++;
  }
  return '$out…\x1b[0m';
}
