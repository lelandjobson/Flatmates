/// Transient operation outcomes. These are events, not saved world state or
/// instructions to show a particular widget. Presentation subscribes separately.
enum OperationOpcode {
  volumeCreated,
  friendCollected,
  assignmentRejected,
  placementRejected,
  deletionRejected,
  drawingRejected,
  cuttingRejected,
  blueprintRejected,
}

class OperationEvent {
  const OperationEvent(this.opcode, {this.reason = '', this.entityId});
  final OperationOpcode opcode;
  final String? entityId;

  /// Available to accessibility and diagnostics without requiring visible prose.
  final String reason;
}
