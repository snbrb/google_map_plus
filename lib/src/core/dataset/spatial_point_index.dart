import 'dart:typed_data';

import '../models/map_bounds.dart';

/// Answers "which points are inside this region of the flat map?".
///
/// ## Why this is an interface rather than one implementation
///
/// There are two reasonable answers to that question. Scanning every point
/// needs nothing built in advance. Consulting a prebuilt spatial structure
/// looks at far fewer points but has to be constructed first.
///
/// Both are provided, both satisfy this contract exactly, and the choice
/// between them is made from measurements rather than intuition — see
/// `benchmark/results.md`.
///
/// ## The contract
///
/// Implementations must return the same *set* of indices for the same bounds,
/// with edges treated as inclusive, and must handle bounds that wrap across the
/// antimeridian. That is strict on purpose: it lets a fast implementation be
/// checked against a simple one by direct comparison, which is the only
/// practical way to trust a spatial structure.
///
/// ## Ordering
///
/// Results are **deterministic but not sorted**. The same query on the same
/// index always returns the same indices in the same order, which is what
/// clustering needs to produce stable output. Different implementations may
/// order them differently.
///
/// This is a deliberate loosening. Guaranteeing ascending order meant sorting
/// the grid's results, and that sort measured as 43% of a typical query and
/// made a zoomed-out query eighty times slower than a plain scan. Nothing
/// downstream needs the order, so the guarantee was not worth its price.
/// Callers that do need a canonical order should sort the result themselves.
abstract interface class SpatialPointIndex {
  /// The indices of every point inside [bounds], in an unspecified but
  /// deterministic order.
  Int32List queryBounds(MapBounds bounds);

  /// How many points this index covers.
  int get pointCount;
}
