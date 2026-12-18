trigger CaseTrigger on Case (before insert, after insert) {
    CaseTriggerHandler handler = new CaseTriggerHandler();
    if (Trigger.isBefore) {
        handler.beforeInsert(Trigger.new);
    } else {
        handler.afterInsert(Trigger.new);
    }
}
