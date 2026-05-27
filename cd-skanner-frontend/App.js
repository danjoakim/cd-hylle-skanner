import { useState } from 'react';
import {
  ActivityIndicator,
  Alert,
  Pressable,
  ScrollView,
  StyleSheet,
  Text,
  View,
} from 'react-native';
import * as ImagePicker from 'expo-image-picker';
import { StatusBar } from 'expo-status-bar';

// Bytt ut med Macens lokale IP (Systeminnstillinger → Nettverk → Wi-Fi → Detaljer)
const MAC_LOCAL_IP = '192.168.10.160';
const API_BASE = `http://${MAC_LOCAL_IP}:8000`;
const SCAN_URL = `${API_BASE}/scan`;

export default function App() {
  const [scanning, setScanning] = useState(false);
  const [plates, setPlates] = useState([]);
  const [error, setError] = useState('');

  async function takePhotoAndScan() {
    setError('');
    setPlates([]);

    const permission = await ImagePicker.requestCameraPermissionsAsync();
    if (!permission.granted) {
      Alert.alert('Kameratilgang', 'Gi appen tilgang til kamera for å ta bilde av hylle.');
      return;
    }

    const result = await ImagePicker.launchCameraAsync({
      mediaTypes: ['images'],
      quality: 0.85,
      allowsEditing: false,
    });

    if (result.canceled || !result.assets?.length) {
      return;
    }

    const asset = result.assets[0];
    setScanning(true);

    try {
      const formData = new FormData();
      formData.append('file', {
        uri: asset.uri,
        type: asset.mimeType || 'image/jpeg',
        name: asset.fileName || 'hylle.jpg',
      });

      const response = await fetch(SCAN_URL, {
        method: 'POST',
        body: formData,
      });

      const bodyText = await response.text();
      let data;
      try {
        data = JSON.parse(bodyText);
      } catch {
        throw new Error(bodyText || `HTTP ${response.status}`);
      }

      if (!response.ok) {
        const detail =
          typeof data === 'object' && data !== null && data.detail
            ? String(data.detail)
            : `HTTP ${response.status}`;
        throw new Error(detail);
      }

      if (!Array.isArray(data)) {
        throw new Error('Uventet svar fra server (forventet JSON-liste).');
      }

      setPlates(data);
    } catch (err) {
      const message =
        err instanceof Error ? err.message : 'Kunne ikke sende bilde til server.';
      setError(message);
    } finally {
      setScanning(false);
    }
  }

  return (
    <View style={styles.screen}>
      <StatusBar style="dark" />
      <Text style={styles.title}>CD-hylle-skanner</Text>
      <Text style={styles.hint}>Backend: {SCAN_URL}</Text>

      <Pressable
        style={[styles.button, scanning && styles.buttonDisabled]}
        onPress={takePhotoAndScan}
        disabled={scanning}
      >
        <Text style={styles.buttonText}>Ta bilde av hylle</Text>
      </Pressable>

      {scanning ? (
        <View style={styles.statusRow}>
          <ActivityIndicator size="small" />
          <Text style={styles.statusText}>Skanner hylle, vennligst vent...</Text>
        </View>
      ) : null}

      {error ? <Text style={styles.error}>{error}</Text> : null}

      {plates.length > 0 ? (
        <ScrollView style={styles.tableScroll}>
          <ScrollView horizontal>
            <View>
              <View style={[styles.row, styles.headerRow]}>
                <Text style={[styles.cell, styles.colNr, styles.headerCell]}>Nr</Text>
                <Text style={[styles.cell, styles.colArtist, styles.headerCell]}>Artist</Text>
                <Text style={[styles.cell, styles.colAlbum, styles.headerCell]}>Album</Text>
                <Text style={[styles.cell, styles.colComment, styles.headerCell]}>Kommentar</Text>
              </View>
              {plates.map((plate) => (
                <View key={String(plate.nr)} style={styles.row}>
                  <Text style={[styles.cell, styles.colNr]}>{plate.nr}</Text>
                  <Text style={[styles.cell, styles.colArtist]}>{plate.artist}</Text>
                  <Text style={[styles.cell, styles.colAlbum]}>{plate.album}</Text>
                  <Text style={[styles.cell, styles.colComment]}>{plate.kommentar || '—'}</Text>
                </View>
              ))}
            </View>
          </ScrollView>
        </ScrollView>
      ) : null}
    </View>
  );
}

const styles = StyleSheet.create({
  screen: {
    flex: 1,
    backgroundColor: '#fff',
    paddingTop: 56,
    paddingHorizontal: 16,
    paddingBottom: 24,
  },
  title: {
    fontSize: 22,
    fontWeight: '600',
    marginBottom: 4,
  },
  hint: {
    fontSize: 12,
    color: '#666',
    marginBottom: 20,
  },
  button: {
    backgroundColor: '#111',
    paddingVertical: 14,
    paddingHorizontal: 20,
    borderRadius: 6,
    alignSelf: 'flex-start',
    marginBottom: 16,
  },
  buttonDisabled: {
    opacity: 0.5,
  },
  buttonText: {
    color: '#fff',
    fontSize: 16,
  },
  statusRow: {
    flexDirection: 'row',
    alignItems: 'center',
    marginBottom: 12,
  },
  statusText: {
    fontSize: 15,
    marginLeft: 10,
  },
  error: {
    color: '#b00020',
    marginBottom: 12,
    fontSize: 14,
  },
  tableScroll: {
    flex: 1,
    marginTop: 8,
  },
  row: {
    flexDirection: 'row',
    borderBottomWidth: 1,
    borderBottomColor: '#ddd',
    paddingVertical: 8,
  },
  headerRow: {
    borderBottomWidth: 2,
    borderBottomColor: '#111',
    backgroundColor: '#f5f5f5',
  },
  cell: {
    fontSize: 14,
    paddingRight: 12,
  },
  headerCell: {
    fontWeight: '600',
  },
  colNr: {
    width: 36,
  },
  colArtist: {
    width: 140,
  },
  colAlbum: {
    width: 160,
  },
  colComment: {
    width: 200,
  },
});
