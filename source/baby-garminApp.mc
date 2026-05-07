using Toybox.Application;
using Toybox.WatchUi;

class baby_garminApp extends Application.AppBase {

    function initialize() {
        AppBase.initialize();
    }

    function getInitialView() {
        return [ new baby_garminView() ];
    }

    function onSettingsChanged() as Void {
        WatchUi.requestUpdate();
    }
}

function getApp() as baby_garminApp {
    return Application.getApp() as baby_garminApp;
}