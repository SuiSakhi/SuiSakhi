function snapshotDocs(snapshot) {
  return snapshot && Array.isArray(snapshot.docs) ? snapshot.docs : [];
}

function mergeSnapshotDocs(...snapshots) {
  return [...new Map(
    snapshots.flatMap(snapshotDocs).map((document) => [document.id, document]),
  ).values()];
}

module.exports = {snapshotDocs, mergeSnapshotDocs};
