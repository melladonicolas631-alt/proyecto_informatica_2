import processing.serial.*;

Serial espPort;
TelemetryLogger logger;
AppState currentAppState = AppState.STATE_DISCONNECTED;

String connectedPortName = "NINGUNO";
int rxDrive = 0;
int rxSteer = 0;

// Tabla de interpolacion lineal por tramos (TP N.9 - Calculo Numerico)
final float[] PWM_POINTS = {0, 90, 170, 255};
final float[] VEL_POINTS = {0, 0, 60, 120}; // cm/s

// Parametros espejo del ESP32 para el modo prueba sin hardware [P]
final int SIM_MIN_START_PWM = 90;
final int SIM_MAX_DRIVE_PWM = 245;
final int SIM_STEER_PWM = 235;
final int SIM_RAMP_STEP = 18;
boolean simMode = false;
int lastSimUpdate = 0;

// Estado de entradas (Mouse + Teclado sincronizados)
char mouseActiveCmd = 0;
boolean keyW = false;
boolean keyS = false;
boolean keyA = false;
boolean keyD = false;
boolean keyBrake = false;

// Botones interactivos de la interfaz
ControlButton btnForward;
ControlButton btnReverse;
ControlButton btnLeft;
ControlButton btnRight;
ControlButton btnBrake;
ControlButton btnSim;

/**
 * Configura la ventana grafica, botones tactiles, historial y puerto serie sin resetear el ESP32.
 */
void setup() {
  size(900, 620);
  smooth(4);
  logger = new TelemetryLogger("datos_auto.txt");

  initButtons();
  initSerialConnection();
}

/**
 * Inicializa la geometria y paleta semantica de los controles clicables.
 */
void initButtons() {
  btnForward = new ControlButton(175, 152, 130, 78, "AVANZAR",   "[ W ]",       "UP",    color(34, 197, 94),  color(21, 128, 61),  'W');
  btnLeft    = new ControlButton(40,  242, 125, 78, "IZQUIERDA", "[ A ]",       "LEFT",  color(56, 189, 248), color(2, 132, 199),  'A');
  btnBrake   = new ControlButton(175, 242, 130, 78, "FRENAR",    "[ ESPACIO ]", "STOP",  color(239, 68, 68),  color(185, 28, 28),  'X');
  btnRight   = new ControlButton(315, 242, 125, 78, "DERECHA",   "[ D ]",       "RIGHT", color(56, 189, 248), color(2, 132, 199),  'D');
  btnReverse = new ControlButton(175, 332, 130, 78, "REVERSA",   "[ S ]",       "DOWN",  color(245, 158, 11), color(180, 83, 9),   'S');
  btnSim     = new ControlButton(762, 28,  104, 48, "PRUEBA",    "Tecla [P]",   "SIM",   color(100, 116, 139), color(139, 92, 246), 'P');
}

/**
 * Abre el puerto serie (priorizando COM3 a 115200 bps) liberando DTR y RTS.
 */
void initSerialConnection() {
  String[] ports = Serial.list();
  printArray(ports);

  if (ports.length > 0) {
    try {
      String targetPort = ports[ports.length - 1];
      for (String p : ports) {
        if (p.equals("COM5")) targetPort = "COM5";
      }
      espPort = new Serial(this, targetPort, 115200);

      // CRITICO: Libera las lineas DTR y RTS para no apagar ni bloquear el ESP32
      espPort.setDTR(false);
      espPort.setRTS(false);

      espPort.bufferUntil('\n');
      connectedPortName = targetPort;
      currentAppState = AppState.STATE_STANDBY;
    } catch (Exception e) {
      currentAppState = AppState.STATE_DISCONNECTED;
    }
  }
}

/**
 * Bucle principal de renderizado de la estacion de control.
 */
void draw() {
  background(18, 22, 30);

  if (simMode) {
    updateSimulation();
  }

  updateCursorFeedback();
  drawHeader();
  drawControlPadPanel();
  drawDashboardPanel();
  drawHistoryPanel();
}

/**
 * Cambia el cursor a mano cuando se posiciona sobre un boton interactivo.
 */
void updateCursorFeedback() {
  boolean overAny = btnForward.isHovered() || btnReverse.isHovered() ||
                    btnLeft.isHovered() || btnRight.isHovered() ||
                    btnBrake.isHovered() || btnSim.isHovered();
  cursor(overAny ? HAND : ARROW);
}

/**
 * Dibuja la cabecera superior con titulo, puerto, semaforo de estado y boton de prueba.
 */
void drawHeader() {
  drawCard(20, 16, 860, 74);

  textAlign(LEFT, TOP);
  fill(245);
  textSize(20);
  text("AUTO RC - PANEL DE CONTROL", 38, 28);

  fill(160, 174, 192);
  textSize(12);
  String modeInfo = simMode ? "MODO PRUEBA ACTIVO (Sin hardware)" : ("Puerto: " + connectedPortName + " | 115200 bps");
  text("UTN FRM - Informatica II | " + modeInfo, 38, 56);

  // Semaforo de estado FSM en lenguaje claro
  color badgeColor = color(100, 116, 139);
  String statusLabel = "SIN CONEXION";
  if (currentAppState == AppState.STATE_STANDBY) {
    badgeColor = color(234, 179, 8);
    statusLabel = "EN ESPERA";
  } else if (currentAppState == AppState.STATE_DRIVING) {
    badgeColor = color(34, 197, 94);
    statusLabel = "EN MARCHA";
  } else if (currentAppState == AppState.STATE_BRAKING) {
    badgeColor = color(239, 68, 68);
    statusLabel = "FRENADO";
  }

  noStroke();
  fill(badgeColor);
  rect(552, 28, 196, 48, 10);

  fill(18, 22, 30);
  textAlign(CENTER, CENTER);
  textSize(14);
  text(statusLabel, 552 + 98, 28 + 18);
  textSize(10);
  text(currentAppState.name(), 552 + 98, 28 + 36);

  btnSim.label = simMode ? "SIM: ON" : "PRUEBA";
  btnSim.display(simMode);
}

/**
 * Dibuja el panel izquierdo con los botones grandes clicables tipo joystick.
 */
void drawControlPadPanel() {
  drawCard(20, 106, 440, 374);

  textAlign(LEFT, TOP);
  fill(240);
  textSize(15);
  text("CONTROLES (Hace clic y mantene apretado)", 40, 122);

  btnForward.display(keyW || mouseActiveCmd == 'W');
  btnLeft.display(keyA || mouseActiveCmd == 'A');
  btnBrake.display(keyBrake || mouseActiveCmd == 'X' || currentAppState == AppState.STATE_BRAKING);
  btnRight.display(keyD || mouseActiveCmd == 'D');
  btnReverse.display(keyS || mouseActiveCmd == 'S');

  // Barra de ayuda contextual al pie del pad
  noStroke();
  fill(22, 27, 37);
  rect(40, 424, 400, 42, 8);

  textAlign(CENTER, CENTER);
  textSize(12);
  if (espPort == null && !simMode) {
    fill(250, 204, 21);
    text("Sin placa conectada: pulsa PRUEBA [P] para testear los botones", 240, 445);
  } else {
    fill(180, 195, 215);
    text("Accion actual: " + getFriendlyActionText(), 240, 445);
  }
}

/**
 * Dibuja el tablero derecho: velocimetro interpolado (TP 9), barra de potencia y auto animado.
 */
void drawDashboardPanel() {
  drawCard(478, 106, 402, 374);

  textAlign(LEFT, TOP);
  fill(240);
  textSize(15);
  text("TABLERO DEL VEHICULO", 498, 122);

  // --- Subpanel 1: Velocidad y Traccion ---
  fill(22, 27, 37);
  stroke(50, 60, 78);
  strokeWeight(1);
  rect(496, 148, 366, 126, 10);

  float velocidadCmS = interpolarVelocidad(rxDrive);
  noStroke();
  textAlign(LEFT, TOP);
  fill(160, 174, 192);
  textSize(11);
  text("VELOCIDAD ESTIMADA (Interpolacion TP9)", 512, 160);

  fill(255);
  textSize(32);
  text(nf(velocidadCmS, 1, 1) + " cm/s", 512, 178);

  // Etiqueta de sentido de marcha
  String dirTag = "DETENIDO";
  color dirColor = color(100, 116, 139);
  if (rxDrive > 0) {
    dirTag = "ADELANTE";
    dirColor = color(34, 197, 94);
  } else if (rxDrive < 0) {
    dirTag = "REVERSA";
    dirColor = color(245, 158, 11);
  }
  fill(dirColor);
  rect(748, 160, 100, 26, 6);
  fill(18, 22, 30);
  textAlign(CENTER, CENTER);
  textSize(11);
  text(dirTag, 798, 173);

  fill(160, 174, 192);
  textAlign(LEFT, TOP);
  textSize(12);
  text("PWM Traccion Real: " + rxDrive + "  (Zona muerta <= 90)", 512, 218);

  // Barra visual centrada en 0 (-255 izquierda / +255 derecha)
  float barX = 512;
  float barY = 240;
  float barW = 336;
  float barH = 20;
  float midX = barX + barW / 2.0;

  fill(38, 46, 60);
  rect(barX, barY, barW, barH, 6);

  float fillW = map(abs(rxDrive), 0, 255, 0, barW / 2.0);
  if (rxDrive > 0) {
    fill(34, 197, 94);
    rect(midX, barY, fillW, barH, 0, 6, 6, 0);
  } else if (rxDrive < 0) {
    fill(245, 158, 11);
    rect(midX - fillW, barY, fillW, barH, 6, 0, 0, 6);
  }
  stroke(220);
  strokeWeight(2);
  line(midX, barY - 2, midX, barY + barH + 2);

  // --- Subpanel 2: Direccion y Esquema Vivo del Auto ---
  fill(22, 27, 37);
  stroke(50, 60, 78);
  strokeWeight(1);
  rect(496, 288, 366, 174, 10);

  noStroke();
  textAlign(LEFT, TOP);
  fill(160, 174, 192);
  textSize(11);
  text("DIRECCION DELANTERA", 512, 302);

  String steerWord = "RECTO";
  color steerColor = color(220);
  if (rxSteer < 0) {
    steerWord = "IZQUIERDA";
    steerColor = color(56, 189, 248);
  } else if (rxSteer > 0) {
    steerWord = "DERECHA";
    steerColor = color(56, 189, 248);
  }

  fill(steerColor);
  textSize(24);
  text(steerWord, 512, 326);

  fill(175, 188, 205);
  textSize(12);
  text("PWM Direccion: " + rxSteer, 512, 366);
  text("Traccion: Canal A (L298N)", 512, 390);
  text("Giro: Canal B con retorno", 512, 410);
  fill(125, 140, 160);
  textSize(11);
  text("Las ruedas muestran el giro real", 512, 438);

  drawCarGraphic(776, 382);
}

/**
 * Dibuja un vehiculo visto desde arriba con ruedas delanteras moviles y luces de estado.
 */
void drawCarGraphic(float cx, float cy) {
  float wheelAngle = 0;
  if (rxSteer < 0) wheelAngle = -28;
  else if (rxSteer > 0) wheelAngle = 28;

  // Etiqueta frente
  textAlign(CENTER, CENTER);
  fill(130, 145, 165);
  textSize(10);
  text("FRENTE", cx, cy - 64);

  // Ruedas traseras (fijas)
  noStroke();
  fill(15, 18, 24);
  rect(cx - 38, cy + 14, 11, 26, 3);
  rect(cx + 27, cy + 14, 11, 26, 3);

  // Ruedas delanteras (orientables segun rxSteer)
  drawWheel(cx - 32, cy - 26, wheelAngle);
  drawWheel(cx + 32, cy - 26, wheelAngle);

  // Chasis principal
  stroke(90, 105, 130);
  strokeWeight(1.5);
  fill(48, 58, 76);
  rect(cx - 28, cy - 48, 56, 96, 14);

  // Parabrisas delantero y luneta trasera
  noStroke();
  fill(120, 175, 220, 180);
  rect(cx - 20, cy - 28, 40, 18, 5);
  fill(80, 110, 145, 140);
  rect(cx - 18, cy + 14, 36, 14, 4);

  // Luces delanteras (brillan al avanzar)
  fill(rxDrive > 0 ? color(253, 224, 71) : color(110, 110, 95));
  rect(cx - 22, cy - 49, 12, 5, 2);
  rect(cx + 10, cy - 49, 12, 5, 2);

  // Luces traseras (rojo intenso al frenar, naranja en reversa)
  color tailColor = color(120, 45, 45);
  if (currentAppState == AppState.STATE_BRAKING) tailColor = color(255, 50, 50);
  else if (rxDrive < 0) tailColor = color(251, 146, 60);
  fill(tailColor);
  rect(cx - 22, cy + 44, 14, 5, 2);
  rect(cx + 8, cy + 44, 14, 5, 2);
}

/**
 * Dibuja una rueda rotada alrededor de su centro.
 */
void drawWheel(float wx, float wy, float angleDeg) {
  pushMatrix();
  translate(wx, wy);
  rotate(radians(angleDeg));
  noStroke();
  fill(15, 18, 24);
  rect(-5.5, -13, 11, 26, 3);
  fill(56, 189, 248, (angleDeg != 0) ? 180 : 0);
  rect(-2, -11, 4, 22, 1);
  popMatrix();
}

/**
 * Dibuja el panel inferior de persistencia (ArrayList + datos_auto.txt en modo append).
 */
void drawHistoryPanel() {
  drawCard(20, 496, 860, 106);

  textAlign(LEFT, TOP);
  fill(255, 210, 100);
  textSize(14);
  text("HISTORIAL EN MEMORIA (ArrayList + datos_auto.txt en Modo Append)", 38, 510);

  // Contador a la derecha
  noStroke();
  fill(45, 54, 72);
  rect(690, 506, 172, 28, 7);
  textAlign(CENTER, CENTER);
  fill(255);
  textSize(12);
  text("Registros: " + logger.getTotalRecords(), 776, 520);

  // Caja de ultimo registro
  fill(22, 27, 37);
  rect(38, 544, 824, 42, 8);
  textAlign(LEFT, CENTER);
  fill(210);
  textSize(13);
  text("Ultimo registro: " + logger.getLastRecordSummary(), 52, 565);
}

/**
 * Dibuja una tarjeta contenedora uniforme.
 */
void drawCard(float x, float y, float w, float h) {
  fill(30, 36, 48);
  stroke(52, 62, 82);
  strokeWeight(1.5);
  rect(x, y, w, h, 14);
  noStroke();
}

/**
 * Retorna una descripcion amigable de la accion en curso.
 */
String getFriendlyActionText() {
  if (currentAppState == AppState.STATE_BRAKING) return "FRENO DE EMERGENCIA ACTIVO";
  String acc = "";
  if (rxDrive > 0) acc += "AVANZANDO";
  else if (rxDrive < 0) acc += "RETROCEDIENDO";

  if (rxSteer < 0) acc += (acc.length() > 0 ? " + " : "") + "GIRANDO IZQUIERDA";
  else if (rxSteer > 0) acc += (acc.length() > 0 ? " + " : "") + "GIRANDO DERECHA";

  return (acc.length() == 0) ? "VEHICULO DETENIDO" : acc;
}

/**
 * TP N.9: Interpolacion lineal por tramos PWM -> Velocidad (cm/s).
 * Puntos calibrados: (0->0), (90->0 zona muerta), (170->60), (255->120).
 */
float interpolarVelocidad(int pwm) {
  float p = constrain(abs(pwm), 0, 255);
  for (int i = 0; i < PWM_POINTS.length - 1; i++) {
    if (p >= PWM_POINTS[i] && p <= PWM_POINTS[i + 1]) {
      float x0 = PWM_POINTS[i];
      float x1 = PWM_POINTS[i + 1];
      float y0 = VEL_POINTS[i];
      float y1 = VEL_POINTS[i + 1];
      return y0 + (y1 - y0) * ((p - x0) / (x1 - x0));
    }
  }
  return 0.0;
}

/**
 * Alterna el modo de simulacion local sin alterar datos_auto.txt.
 */
void toggleSimMode() {
  simMode = !simMode;
  rxDrive = 0;
  rxSteer = 0;
  if (simMode) {
    currentAppState = AppState.STATE_STANDBY;
  } else {
    currentAppState = (espPort != null) ? AppState.STATE_STANDBY : AppState.STATE_DISCONNECTED;
  }
}

/**
 * Simula la rampa del ESP32 cada 20 ms para probar la interfaz sin hardware.
 */
void updateSimulation() {
  if (millis() - lastSimUpdate < 20) return;
  lastSimUpdate = millis();

  if (keyBrake || mouseActiveCmd == 'X') {
    rxDrive = 0;
    rxSteer = 0;
    currentAppState = AppState.STATE_BRAKING;
    return;
  }

  if (keyW || mouseActiveCmd == 'W') {
    if (rxDrive < SIM_MIN_START_PWM) rxDrive = SIM_MIN_START_PWM;
    else rxDrive = min(rxDrive + SIM_RAMP_STEP, SIM_MAX_DRIVE_PWM);
  } else if (keyS || mouseActiveCmd == 'S') {
    if (rxDrive > -SIM_MIN_START_PWM) rxDrive = -SIM_MIN_START_PWM;
    else rxDrive = max(rxDrive - SIM_RAMP_STEP, -SIM_MAX_DRIVE_PWM);
  } else {
    rxDrive = 0;
  }

  if (keyA || mouseActiveCmd == 'A') rxSteer = -SIM_STEER_PWM;
  else if (keyD || mouseActiveCmd == 'D') rxSteer = SIM_STEER_PWM;
  else rxSteer = 0;

  if (rxDrive != 0 || rxSteer != 0) currentAppState = AppState.STATE_DRIVING;
  else if (currentAppState != AppState.STATE_BRAKING) currentAppState = AppState.STATE_STANDBY;
}

/**
 * Envia un caracter unico por UART si existe conexion activa.
 */
void sendCommand(char cmd) {
  if (espPort != null) {
    espPort.write(cmd);
  }
}

/**
 * Maneja el clic sobre los botones graficos (patron hombre muerto).
 */
void mousePressed() {
  if (btnSim.isHovered()) {
    toggleSimMode();
    return;
  }
  if (btnForward.isHovered()) {
    mouseActiveCmd = 'W';
    sendCommand('W');
  } else if (btnReverse.isHovered()) {
    mouseActiveCmd = 'S';
    sendCommand('S');
  } else if (btnLeft.isHovered()) {
    mouseActiveCmd = 'A';
    sendCommand('A');
  } else if (btnRight.isHovered()) {
    mouseActiveCmd = 'D';
    sendCommand('D');
  } else if (btnBrake.isHovered()) {
    mouseActiveCmd = 'X';
    sendCommand('X');
  }
}

/**
 * Al soltar el mouse (incluso fuera del boton), detiene el actuador correspondiente.
 */
void mouseReleased() {
  if (mouseActiveCmd == 'W' || mouseActiveCmd == 'S') {
    sendCommand('F');
  } else if (mouseActiveCmd == 'A' || mouseActiveCmd == 'D') {
    sendCommand('C');
  }
  mouseActiveCmd = 0;
}

/**
 * Transmite el caracter de comando al presionar una tecla en la ventana.
 */
void keyPressed() {
  if (key == 'p' || key == 'P') {
    toggleSimMode();
    return;
  }
  if ((key == 'w' || key == 'W') && !keyW) { keyW = true; sendCommand('W'); }
  if ((key == 's' || key == 'S') && !keyS) { keyS = true; sendCommand('S'); }
  if ((key == 'a' || key == 'A') && !keyA) { keyA = true; sendCommand('A'); }
  if ((key == 'd' || key == 'D') && !keyD) { keyD = true; sendCommand('D'); }
  if (key == ' ' && !keyBrake) { keyBrake = true; sendCommand('X'); }
}

/**
 * Transmite el caracter de parada al soltar la tecla correspondiente.
 */
void keyReleased() {
  if (key == 'w' || key == 'W') { keyW = false; if (!keyS) sendCommand('F'); }
  if (key == 's' || key == 'S') { keyS = false; if (!keyW) sendCommand('F'); }
  if (key == 'a' || key == 'A') { keyA = false; if (!keyD) sendCommand('C'); }
  if (key == 'd' || key == 'D') { keyD = false; if (!keyA) sendCommand('C'); }
  if (key == ' ') { keyBrake = false; }
}

/**
 * Procesa las tramas de telemetria entrantes y actualiza la FSM y el archivo.
 */
void serialEvent(Serial port) {
  String line = port.readStringUntil('\n');
  if (line == null) return;
  line = trim(line);

  if (line.startsWith("ST:")) {
    String[] parts = split(line, ',');
    if (parts.length == 3) {
      int st = int(trim(parts[0].replace("ST:", "")));
      rxDrive = int(trim(parts[1].replace("DRV:", "")));
      rxSteer = int(trim(parts[2].replace("STR:", "")));

      if (st == 0) currentAppState = AppState.STATE_STANDBY;
      else if (st == 1) currentAppState = AppState.STATE_DRIVING;
      else if (st == 2) currentAppState = AppState.STATE_BRAKING;

      if (rxDrive != 0 || rxSteer != 0) {
        logger.addRecord(st, rxDrive, rxSteer);
      }
    }
  }
}

/**
 * Clase auxiliar para renderizado e interaccion de botones en pantalla.
 */
class ControlButton {
  float x, y, w, h;
  String label;
  String sublabel;
  String iconType;
  color baseColor;
  color activeColor;
  char cmd;

  ControlButton(float x, float y, float w, float h, String label, String sublabel, String iconType, color baseColor, color activeColor, char cmd) {
    this.x = x;
    this.y = y;
    this.w = w;
    this.h = h;
    this.label = label;
    this.sublabel = sublabel;
    this.iconType = iconType;
    this.baseColor = baseColor;
    this.activeColor = activeColor;
    this.cmd = cmd;
  }

  boolean isHovered() {
    return mouseX >= x && mouseX <= x + w && mouseY >= y && mouseY <= y + h;
  }

  void display(boolean isPressed) {
    boolean hover = isHovered();
    float offsetY = isPressed ? 2 : 0;

    // Sombra inferior para efecto de boton fisico
    noStroke();
    if (!isPressed) {
      fill(10, 12, 18, 160);
      rect(x, y + 4, w, h, 12);
    }

    // Cuerpo del boton
    color fillCol = isPressed ? activeColor : baseColor;
    if (hover && !isPressed) {
      fillCol = lerpColor(baseColor, color(255), 0.14);
    }

    stroke(isPressed ? color(255) : color(255, 255, 255, 50));
    strokeWeight(isPressed ? 2.5 : 1);
    fill(fillCol);
    rect(x, y + offsetY, w, h, 12);

    // Icono direccional (excepto en el boton compacto SIM)
    noStroke();
    fill(18, 22, 30);
    if (!iconType.equals("SIM")) {
      drawIcon(x + w / 2.0, y + 21 + offsetY);
      textAlign(CENTER, CENTER);
      textSize(13);
      text(label, x + w / 2.0, y + 47 + offsetY);
      fill(18, 22, 30, 190);
      textSize(10);
      text(sublabel, x + w / 2.0, y + 64 + offsetY);
    } else {
      fill(255);
      textAlign(CENTER, CENTER);
      textSize(12);
      text(label, x + w / 2.0, y + 17 + offsetY);
      fill(230);
      textSize(10);
      text(sublabel, x + w / 2.0, y + 34 + offsetY);
    }
  }

  void drawIcon(float cx, float cy) {
    if (iconType.equals("UP")) {
      triangle(cx, cy - 8, cx - 10, cy + 7, cx + 10, cy + 7);
    } else if (iconType.equals("DOWN")) {
      triangle(cx, cy + 8, cx - 10, cy - 7, cx + 10, cy - 7);
    } else if (iconType.equals("LEFT")) {
      triangle(cx - 10, cy, cx + 7, cy - 8, cx + 7, cy + 8);
    } else if (iconType.equals("RIGHT")) {
      triangle(cx + 10, cy, cx - 7, cy - 8, cx - 7, cy + 8);
    } else if (iconType.equals("STOP")) {
      rect(cx - 8, cy - 8, 16, 16, 3);
    }
  }
}
