# Apuntes Rapidos - Jeroquest (POO, Herencia, Polimorfismo)

## 1) Mapa mental del proyecto

- Entrada: `JeroquestMain.main()`
- Control del juego: `Controller` (singleton)
- Estado del juego: `Game` (personajes + tablero + ronda)
- Modelo tablero: `Board`, `Square`, `Position`, `Piece`
- Modelo unidades: `Character` -> `Hero`/`Monster` -> clases concretas
- GUI: `JeroquestWindow`, `MyPanelBoard`, `MyJLabelCharacter`

## 2) Jerarquia importante para examen

- `Character` es abstracta e implementa `Piece` + `GraphicalPiece`.
- `Hero` y `Monster` son abstractas y redefinen:
  - `defend(int impacts)`
  - `isEnemy(Character c)`
- Clases concretas (`Barbarian`, `Dwarf`, `Goblin`, `Mummy`) redefinen:
  - `toChar()`
  - `getImage()`

## 3) Polimorfismo clave (lo que suele preguntar el examen)

- El array del juego es `Character[]`.
- En runtime, cada objeto usa su implementacion real de:
  - `defend(...)`
  - `isEnemy(...)`
  - `getAttack()` (en `Hero`, depende del `Weapon`)
  - `toChar()` y `getImage()`

## 4) Flujo de un turno

1. `Controller.resolveRound()` recorre `Character[]`.
2. Si esta vivo: `c.resolveTurn()`.
3. `Character.resolveTurn()` hace:
   - `actionCombat()`
   - `actionMovement()`
4. `actionCombat()`:
   - Busca objetivos con `validTargets()`
   - Ataca uno aleatorio con `combat(target)`
5. `combat(target)`:
   - `impacts = this.attack()`
   - `wounds = target.defend(impacts)` (polimorfismo)
   - Si muere: `Board.removePiece(target)`

## 5) Receta para implementar un personaje nuevo

### Opcion A: nuevo Hero

1. Crear clase `XxxHero extends Hero`.
2. Definir constantes `MOVEMENT`, `ATTACK`, `DEFENCE`, `BODY`.
3. Constructor:
   - llama a `super(name, MOVEMENT, ATTACK, DEFENCE, BODY, player, new Weapon(...))`
4. Sobrescribir:
   - `toChar()` (letra unica)
   - `getImage()` (icono)
5. Solo si el enunciado lo pide:
   - sobrescribir `defend`, `resolveTurn`, `isAtRange`, `actionCombat`, etc.

### Opcion B: nuevo Monster

1. Crear clase `XxxMonster extends Monster`.
2. Definir constantes base.
3. Constructor: `super(name, MOVEMENT, ATTACK, DEFENCE, BODY)`.
4. Sobrescribir:
   - `toChar()`
   - `getImage()`
5. Sobrescribir logica extra solo si el enunciado lo pide.

## 6) Donde tocar para "meterlo en partida"

- `Game` constructor: donde se crean heroes/monstruos aleatorios.
- Si te piden que aparezca el nuevo tipo, modifica esa creacion.

## 7) Checklist de correccion rapida (modo examen)

- Compila.
- El personaje nuevo hereda de la superclase correcta.
- Constructor correcto (`super(...)` correcto).
- `toChar()` no repite letra existente.
- `getImage()` apunta a recurso valido.
- Si cambia combate/defensa, respeta que `body` nunca baje de 0.
- Si muere, el tablero debe eliminarlo (`removePiece` ya esta en `combat` base).
- No romper `isEnemy` salvo que el enunciado introduzca facciones nuevas.

## 8) Plantilla minima (hero)

```java
public class Knight extends Hero {
    protected static final int MOVEMENT = 5;
    protected static final int ATTACK = 2;
    protected static final int DEFENCE = 3;
    protected static final int BODY = 6;

    public Knight(String name, String player) {
        super(name, MOVEMENT, ATTACK, DEFENCE, BODY, player, new Weapon("Longsword", 3));
    }

    @Override
    public char toChar() {
        return 'K';
    }

    @Override
    public Icon getImage() {
        return icon;
    }
}
```

## 9) Idea clave para no liarte en examen

Primero define bien la herencia (que es), luego el comportamiento (que hace).
Si dudas, toca lo minimo: constructor + `toChar` + `getImage`.
