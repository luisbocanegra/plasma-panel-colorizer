import org.kde.plasma.workspace.dbus as DBus

DBus.DBusServiceWatcher {
    property bool systemBus: false
    busType: systemBus ? DBus.BusType.System : DBus.BusType.Session
}
