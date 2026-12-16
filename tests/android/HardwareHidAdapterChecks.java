package org.flexscript.collie;

import android.bluetooth.BluetoothAdapter;
import android.bluetooth.BluetoothDevice;
import android.bluetooth.BluetoothManager;
import android.bluetooth.BluetoothProfile;
import java.io.File;
import java.io.IOException;
import org.json.JSONObject;

/** Isolated callback ordering test. Never registers an app or a live VM handle. */
public final class HardwareHidAdapterChecks {
    private static void require(boolean ok,String message)throws IOException{
        if(!ok)throw new IOException(message);
    }

    private static JSONObject take(HardwareHid.Endpoint endpoint,String expected)throws Exception{
        Object value=endpoint.next(0);
        require(value instanceof JSONObject&&expected.equals(((JSONObject)value).optString("event")),
                "Expected HID adapter event "+expected);
        return (JSONObject)value;
    }

    public static JSONObject run(MainActivity host,File root)throws Exception{
        BluetoothAdapter adapter=host.getSystemService(BluetoothManager.class).getAdapter();
        BluetoothDevice device=adapter.getRemoteDevice("02:00:00:00:00:01");
        BluetoothDevice other=adapter.getRemoteDevice("02:00:00:00:00:02");
        HardwareHid.Endpoint endpoint=new HardwareHid.Endpoint(
                new VmHardware.Context(host,root),adapter,null,null,null,1000);
        endpoint.state="registered";
        try{
            endpoint.callback.onConnectionStateChanged(device,BluetoothProfile.STATE_CONNECTED);
            String first=take(endpoint,"connected").getString("peer");
            endpoint.callback.onConnectionStateChanged(device,BluetoothProfile.STATE_DISCONNECTED);
            require(first.equals(take(endpoint,"disconnected").getString("peer"))
                    &&endpoint.peers.isEmpty()&&endpoint.events.isEmpty(),
                    "A disconnect must expire the peer without reporting an unplug");
            endpoint.callback.onVirtualCableUnplug(other);
            require(take(endpoint,"virtual_cable_unplug").isNull("peer"),
                    "A different address cannot inherit the disconnected peer");
            endpoint.callback.onVirtualCableUnplug(device);
            JSONObject late=take(endpoint,"virtual_cable_unplug");
            require(first.equals(late.getString("peer"))&&device.getAddress().equals(late.getString("address"))
                    &&endpoint.peers.isEmpty(),"A delayed unplug must identify the expired peer only");
            endpoint.callback.onVirtualCableUnplug(device);
            require(take(endpoint,"virtual_cable_unplug").isNull("peer"),"Reused a consumed peer ID");
            endpoint.callback.onConnectionStateChanged(device,BluetoothProfile.STATE_CONNECTED);
            String second=take(endpoint,"connected").getString("peer");
            endpoint.callback.onConnectionStateChanged(device,BluetoothProfile.STATE_DISCONNECTED);
            take(endpoint,"disconnected");
            endpoint.callback.onConnectionStateChanged(device,BluetoothProfile.STATE_CONNECTED);
            String third=take(endpoint,"connected").getString("peer");
            endpoint.callback.onVirtualCableUnplug(device);
            require(!third.equals(second)&&third.equals(take(endpoint,"virtual_cable_unplug").getString("peer")),
                    "An active peer must supersede its previous connection");
        }finally{
            endpoint.close();
        }
        endpoint.callback.onVirtualCableUnplug(device);
        require(endpoint.events.isEmpty(),"A retired endpoint accepted a late callback");
        return new JSONObject().put("ok",true).put("isolated_adapter_test",true)
                .put("platform_callback_tested",false).put("physical_radio_verified",false);
    }
}
