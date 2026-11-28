/// Keeps a saved priority order in step with the proxies a profile has now.
///
/// This is the rule of the per-profile editor. A multi-profile Priority group does not use it:
/// the group's order is the tag order `buildPriorityGroup` produces, which the core receives, and
/// it is shown read-only in `priority_group_order_dialog.dart`.
///
/// The saved tags that are still available keep their exact order (the first is the primary, the
/// rest are reserves). A tag the profile no longer has is dropped, and the available proxies that
/// were not in the saved order follow the order they have in the profile. A repeated tag is kept
/// once. An empty saved order therefore materializes the profile's own order, which is what the
/// Core does when `priority-order` is empty.
List<String> reconcilePriorityOrder(Iterable<String> saved, Iterable<String> available) {
  final availableTags = available.toList();
  final inProfile = availableTags.toSet();
  final seen = <String>{};
  final order = <String>[];
  for (final tag in saved) {
    if (inProfile.contains(tag) && seen.add(tag)) order.add(tag);
  }
  for (final tag in availableTags) {
    if (seen.add(tag)) order.add(tag);
  }
  return order;
}
