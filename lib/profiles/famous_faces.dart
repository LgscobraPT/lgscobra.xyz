import 'avatar_cut.dart';
import 'avatar_gallery.dart';

/// Characters nearly everyone knows from films and series, cut by hand out of
/// the pictures that TMDB has of those. The cut is around the face: its middle
/// as parts of the width and height, and its side as a part of the height.
abstract final class FamousFaces {
  /// Where TMDB keeps its pictures.
  static const from = 'https://image.tmdb.org/t/p/';

  static final films = _cut(const [
    ('Joker', 'hkBaDkMWbLaf8B1lsWsKX7Ew3Xq', 0.365, 0.28, 0.48),
    ('Arthur Fleck', 'n6bUvigpRFqSwmPp1m2YADdbRBc', 0.46, 0.34, 0.56),
    ('Vito Corleone', 'tmU7GeKVybMWFButWEGl2M4GeiP', 0.53, 0.27, 0.5),
    ('Vincent Vega', 'suaEOtk1N1sgg2MTM7oZd2cfVp3', 0.42, 0.24, 0.4),
    ('Jules Winnfield', 'suaEOtk1N1sgg2MTM7oZd2cfVp3', 0.7, 0.23, 0.4),
    ('Tyler Durden', 'rr7E0NoGKxvbkb89eR1GwfoYjpA', 0.44, 0.19, 0.34),
    ('Neo', 'icmmSD4vTTDKOq2vvdulafOGw93', 0.755, 0.26, 0.42),
    ('Trinity', 'icmmSD4vTTDKOq2vvdulafOGw93', 0.3, 0.225, 0.45),
    ('Forrest Gump', 'qdIMHd4sEfJSckfVJfKQvisL02a', 0.555, 0.17, 0.3),
    ('John Wick', 'h8gHn0OzBoaefsYseUByqsmEDMY', 0.48, 0.3, 0.32),
    ('Harry Potter', 'hziiv14OpD73u9gAak4XDDfBKa2', 0.525, 0.28, 0.46),
    ('Hermione Granger', 'hziiv14OpD73u9gAak4XDDfBKa2', 0.385, 0.47, 0.35),
    ('Ron Weasley', 'hziiv14OpD73u9gAak4XDDfBKa2', 0.255, 0.37, 0.34),
    ('Frodo Baggins', 'x2RS3uTcsJJ9IfjNPcgDmukoEcQ', 0.5, 0.5, 0.5),
    ('Aragorn', 'x2RS3uTcsJJ9IfjNPcgDmukoEcQ', 0.36, 0.24, 0.42),
    ('Gandalf', 'x2RS3uTcsJJ9IfjNPcgDmukoEcQ', 0.69, 0.34, 0.44),
    ('Arwen', 'x2RS3uTcsJJ9IfjNPcgDmukoEcQ', 0.18, 0.6, 0.35),
    ('Spider-Man', 'iQFcwSGbZXMkeyKrxbPnwnRo5fl', 0.605, 0.28, 0.4),
    ('Peter Parker', '14QbnygCuTO0vl7CAFmPf1fgZfV', 0.5, 0.24, 0.42),
    ('Iron Man', 'cyecB7godJ6kNHGONFjUyVN9OX5', 0.655, 0.27, 0.5),
    ('Tony Stark', 'cyecB7godJ6kNHGONFjUyVN9OX5', 0.835, 0.27, 0.3),
    ('Thanos', 'lmZFxXgJE3vgrciwuDib0N8CfQo', 0.505, 0.16, 0.3),
    ('Deadpool', 'en971MEXui9diirXlogOrPKmsEn', 0.575, 0.27, 0.5),
    ('Wolverine', 'yDHYTfA3R0jFYba16jBB1ef8oIt', 0.655, 0.27, 0.48),
    ('Jack Sparrow', 'wW7Wt5bXzPy4VOEE4LTIUDyDgBo', 0.35, 0.23, 0.38),
    ('Elizabeth Swann', 'wW7Wt5bXzPy4VOEE4LTIUDyDgBo', 0.69, 0.25, 0.36),
    ('Paul Atreides', 'jYEW5xZkZk2WTrdbMGAPFuBqbDc', 0.54, 0.23, 0.36),
    ('Cooper', 'rAiYTfKGqDCRIIqo664sY9XZIvQ', 0.46, 0.27, 0.4),
    ('Barbie', 'nHf61UzkfFno5X1ofIhugCPus2R', 0.77, 0.41, 0.6),
    ('Django', '2oZklIzUbvZXXzIFzv7Hi68d6xf', 0.62, 0.18, 0.36),
    ('Dr. King Schultz', '2oZklIzUbvZXXzIFzv7Hi68d6xf', 0.295, 0.2, 0.36),
    ('Jordan Belfort', '7Nwnmyzrtd0FkcRyPqmdzTPppQa', 0.5, 0.17, 0.34),
    ('Andy Dufresne', 'kXfqcdQKsToO0OUXHcrrNCHDBzO', 0.305, 0.28, 0.3),
    ('Red', 'kXfqcdQKsToO0OUXHcrrNCHDBzO', 0.625, 0.15, 0.28),
    ('Paul Edgecomb', 'l6hQWH9eDksNJNiXWYRkWqikOdu', 0.54, 0.34, 0.68),
    ('John Coffey', 'l6hQWH9eDksNJNiXWYRkWqikOdu', 0.47, 0.73, 0.36),
    ('Rose', 'rzdPqYx7Um4FUZeD8wpXqjAUcEm', 0.67, 0.4, 0.78),
    ('Jack Dawson', 'rzdPqYx7Um4FUZeD8wpXqjAUcEm', 0.36, 0.42, 0.8),
    ('Neytiri', 'vL5LR6WdxWPjLPFRLe133jXWsh5', 0.36, 0.25, 0.5),
    ('Jake Sully', 'vL5LR6WdxWPjLPFRLe133jXWsh5', 0.55, 0.25, 0.5),
    ('Ronal', '198vrF8k7mfQ4FjDJsBmdQcaiyq', 0.23, 0.42, 0.42),
    ('Tonowari', '198vrF8k7mfQ4FjDJsBmdQcaiyq', 0.68, 0.28, 0.45),
    ('Kim Ki-taek', 'TU9NIjwzjoKPwQHoHshkFcQUCG', 0.43, 0.3, 0.32),
    ('Kim Ki-woo', 'TU9NIjwzjoKPwQHoHshkFcQUCG', 0.27, 0.29, 0.32),
    ('Kim Ki-jung', 'TU9NIjwzjoKPwQHoHshkFcQUCG', 0.81, 0.22, 0.32),
  ]);

  static final series = _cut(const [
    ('Walter White', '9faGSFi5jam6pDWGNd0p8JcJgXQ', 0.715, 0.3, 0.3),
    ('Jesse Pinkman', '9faGSFi5jam6pDWGNd0p8JcJgXQ', 0.295, 0.35, 0.3),
    ('Thomas Shelby', 'wiE9doxiLwq3WCGamDIOb2PqBqc', 0.5, 0.18, 0.3),
    ('Wednesday Addams', 'iHSwvRVsRyxpX7FE7GbviaDvgGZ', 0.525, 0.35, 0.36),
    ('Billy Butcher', 'mGVrXeIjyecj6TKmwPVpHlscEmw', 0.49, 0.28, 0.55),
    ('Homelander', 'mGVrXeIjyecj6TKmwPVpHlscEmw', 0.725, 0.75, 0.26),
    ('The Mandalorian', '9ijMGlJKqcslswWUzTEwScm82Gs', 0.555, 0.21, 0.42),
    ('Geralt of Rivia', 'jBJWaqoSCiARWtfV0GlqHrcdidd', 0.465, 0.25, 0.36),
    ('Ciri', 'jBJWaqoSCiARWtfV0GlqHrcdidd', 0.56, 0.5, 0.3),
    ('Rhaenyra Targaryen', 'etj8E2o0Bud0HkONVQPjyCkIvpv', 0.585, 0.28, 0.27),
    ('Alicent Hightower', 'etj8E2o0Bud0HkONVQPjyCkIvpv', 0.405, 0.27, 0.27),
    ('Lucifer', 'ta5oblpMlEcIPIS2YGcq9XEkWK2', 0.515, 0.2, 0.4),
    ('Rachel Green', 'l0qVZIpXtIo7km9u5Yqh0nKPOr5', 0.33, 0.36, 0.36),
    ('Ross Geller', 'l0qVZIpXtIo7km9u5Yqh0nKPOr5', 0.45, 0.28, 0.36),
    ('Monica Geller', 'l0qVZIpXtIo7km9u5Yqh0nKPOr5', 0.59, 0.36, 0.36),
    ('Chandler Bing', 'l0qVZIpXtIo7km9u5Yqh0nKPOr5', 0.205, 0.24, 0.38),
    ('Joey Tribbiani', 'l0qVZIpXtIo7km9u5Yqh0nKPOr5', 0.695, 0.28, 0.36),
    ('Phoebe Buffay', 'l0qVZIpXtIo7km9u5Yqh0nKPOr5', 0.815, 0.38, 0.38),
  ]);

  static final animated = _cut(const [
    ('Vi', 'rkB4LyZHo1NHXFEDHl9vSD9r1lI', 0.52, 0.42, 0.75),
    ('Jinx', 'rkB4LyZHo1NHXFEDHl9vSD9r1lI', 0.75, 0.48, 0.3),
    ('Woody', '3Rfvhy1Nl6sSGJwyjb0QiZzZYlB', 0.85, 0.2, 0.4),
    ('Buzz Lightyear', '3Rfvhy1Nl6sSGJwyjb0QiZzZYlB', 0.51, 0.27, 0.42),
    ('Mario', '9n2tJBplPbgR2ca05hS5CKXwP2c', 0.47, 0.42, 0.32),
    ('Luigi', '9n2tJBplPbgR2ca05hS5CKXwP2c', 0.59, 0.47, 0.25),
    ('Peach', '9n2tJBplPbgR2ca05hS5CKXwP2c', 0.52, 0.66, 0.25),
    ('Bowser', '9n2tJBplPbgR2ca05hS5CKXwP2c', 0.41, 0.15, 0.3),
    ('Puss in Boots', 'r9PkFnRUIthgBp2JZZzD380MWZy', 0.49, 0.27, 0.5),
    ('Joy', 'stKGOm8UyhuLPR9sZLjs5AkmncA', 0.54, 0.5, 0.4),
    ('Sadness', 'stKGOm8UyhuLPR9sZLjs5AkmncA', 0.12, 0.77, 0.4),
    ('Anger', 'stKGOm8UyhuLPR9sZLjs5AkmncA', 0.7, 0.8, 0.36),
    ('Disgust', 'stKGOm8UyhuLPR9sZLjs5AkmncA', 0.41, 0.8, 0.36),
    ('Anxiety', 'stKGOm8UyhuLPR9sZLjs5AkmncA', 0.38, 0.42, 0.36),
    ('Envy', 'stKGOm8UyhuLPR9sZLjs5AkmncA', 0.11, 0.44, 0.3),
    ('Embarrassment', 'stKGOm8UyhuLPR9sZLjs5AkmncA', 0.871, 0.52, 0.46),
    ('Rick Sanchez', 'eV3XnUul4UfIivz3kxgeIozeo50', 0.165, 0.67, 0.4),
  ]);

  static List<AvatarChoice> _cut(List<(String, String, double, double, double)> faces) => [
    for (final (name, picture, x, y, side) in faces)
      AvatarChoice(
        name: name,
        value: _address('w1920_and_h1080_bestv2', picture, x, y, side),
        preview: _address(side < 0.45 ? 'w1280' : 'w780', picture, x, y, side),
      ),
  ];

  static String _address(String size, String picture, double x, double y, double side) =>
      AvatarCut(x: x, y: y, side: side, aspect: 16 / 9).behind('$from$size/$picture.jpg');
}
