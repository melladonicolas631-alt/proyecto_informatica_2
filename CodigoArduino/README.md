# Firmware ESP32 - Vehículo RC y Telemetría (Informática II)

Firmware desarrollado en C++ para **ESP32-WROOM-32**, encargado del control de tracción y dirección mediante puente H **L298N**, ejecución de la Máquina de Estados Finitos (FSM) y comunicación dual (Bluetooth BLE + UART 115200 bps).

---

## 1. Estructura de Archivos (POO)

* **`Auto_dabble.ino`**: Programa principal. Gestiona la FSM (`STATE_STANDBY`, `STATE_ACTIVE`, `STATE_BRAKE`), lectura no bloqueante de UART, entrada BLE por Dabble, LED indicador y envío de telemetría cada 200 ms.
* **`ChassisActuator.h`**: Declaración de la clase propia `ChassisActuator` y prototipos de métodos.
* **`ChassisActuator.cpp`**: Implementación de la clase (configuración PWM a 1 kHz / 8 bits y control de ambos canales del L298N).

---

## 2. Requisitos de Compilación (Arduino IDE)

* **Placa:** `ESP32 Dev Module`
* **Core:** **ESP32 Core 3.x** (utiliza la API `ledcAttach` / `ledcWrite`)
* **Librería externa requerida:** `DabbleESP32` (nombre Bluetooth: `Auto_Nicolas`)
* **Configuración interna aplicada en `setup()`:** Reloj de CPU en 80 MHz y detector de *Brownout* deshabilitado para tolerar picos inductivos de los motores.

> **Advertencia eléctrica:** Antes de conectar el cable USB a la PC para cargar el firmware, desconectar siempre la línea `+5V` proveniente del L298N hacia el pin `VIN` del ESP32, manteniendo `GND` común.

---

## 3. Mapa de Pines (ESP32 → L298N)

| Subsistema | Señal L298N | Pin ESP32 | Descripción |
| :--- | :--- | :--- | :--- |
| **Tracción (Canal A)** | `ENA` | `GPIO 14` (D14) | PWM de velocidad (1 kHz, 8 bits) |
| **Tracción (Canal A)** | `IN1` | `GPIO 12` (D12) | Sentido A (avance / reversa) |
| **Tracción (Canal A)** | `IN2` | `GPIO 13` (D13) | Sentido B (avance / reversa) |
| **Dirección (Canal B)** | `ENB` | `GPIO 25` (D25) | PWM de fuerza de giro (1 kHz, 8 bits) |
| **Dirección (Canal B)** | `IN3` | `GPIO 26` (D26) | Sentido de dirección A (ajustado por software) |
| **Dirección (Canal B)** | `IN4` | `GPIO 27` (D27) | Sentido de dirección B (ajustado por software) |
| **Indicador FSM** | LED integrado | `GPIO 2` (D2) | Señalización visual de estado |

### Señalización del LED de Estado (`GPIO 2`)
* **Parpadeo lento (1 Hz):** `STATE_STANDBY` (vehículo en espera).
* **Encendido fijo:** `STATE_ACTIVE` (tracción o dirección en movimiento).
* **Parpadeo rápido (5 Hz):** `STATE_BRAKE` (freno de emergencia activo).

---

## 4. Protocolo Serie (UART a 115200 bps)

### Comandos entrantes (Processing → ESP32)
Recepción no bloqueante de carácter único:
* `W` / `S`: Acelerar hacia adelante / reversa (con compensación de zona muerta desde PWM `90` y rampa paso `18` hasta `245`).
* `F`: Detener motor de tracción.
* `A` / `D`: Girar dirección a izquierda / derecha (PWM `235`).
* `C`: Centrar dirección (liberar motor con retorno mecánico).
* `X`: Activar freno de emergencia (`STATE_BRAKE`).

### Telemetría saliente (ESP32 → Processing)
Transmitida cada **200 ms** en formato de texto plano:
```text
ST:<estado>,DRV:<pwm_traccion>,STR:<pwm_direccion>