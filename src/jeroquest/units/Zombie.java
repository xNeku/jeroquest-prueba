/*
 * Programming Methodology Practice. Jeroquest - An example of Object Oriented
 * 
 * @author Programming Methodology Professors
 *
 */
package jeroquest.units;

import javax.swing.Icon;
import javax.swing.ImageIcon;

import jeroquest.boardgame.Dice;
import jeroquest.boardgame.Position;
import jeroquest.logic.Controller;
import jeroquest.utils.DynamicVectorCharacters;
import jeroquest.utils.DynamicVectorPosition;

/**
 * Class that represents a Mummy monster character in the game
 *
 * @author Programming Methodology Professors
 */
public class Zombie extends Monster {

	// initial values for the attributes
	protected static final int MOVEMENT = 4;
	protected static final int ATTACK = 3;
	protected static final int DEFENCE = 0;
	protected static final int BODY = 3;

	/**
	 * Create a mummy from its name
	 * 
	 * @param name name of the mummy
	 */
	public Zombie(String name) {
		super(name, MOVEMENT, ATTACK, DEFENCE, BODY);
	}

	/************************************************
	 * Interface Piece implementation
	 **********************************************/

	/**
	 * Generate a text representation of the character in the board (implementing an
	 * abstract method)
	 * 
	 * @return the text representation of the object in the board
	 */
	@Override
	public char toChar() {
		return 'Z';
	}

	/************************************************
	 * Interface GraphicElement implementation
	 **********************************************/

	// Icon of a mummy
	private static Icon icon = new ImageIcon(ClassLoader.getSystemResource("jeroquest/gui/images/zombie.gif"));

	@Override
	public Icon getImage() {
		return icon;
	}
	
	@Override
	public int defend(int impacts) {
		return super.defend(0);
		//no sufre impactos de nadie el muy maquina
	}

	//metodo que cuando es llamado le baja 1 la vida al bicho, siempre q tenga vida jeje
	//luego tendremos que callearlo cada vez que pase una ronda
	public void degradation() {
		if (this.getBody() > 0) {
			
			System.out.println(this.getName() + " Pierde 1 de Vida");
			this.setBody(this.getBody() - 1);
		}
	}
	
	
	
	//debemos hacer que el zombie busque antes a @Barbarian que a otra clase
	@Override
	public boolean actionCombat() {
		// Attack a random enemy
		DynamicVectorCharacters targets = validTargets();

		if (targets.length() > 0) {
			Character target = null;
			
			//buscamos barbaros
			for( int x = 0; x < targets.length() && target == null; x++)
				if (targets.get(x) instanceof Barbarian)
					target = targets.get(x);
			
			//si no es barbaro, pilla uno cualquiera
			if(target == null)
				target = targets.get(Dice.roll(targets.length()) - 1);
			
			
			String message = String.format("%s %s attacks to %s %s", getName(), getPosition(), target.getName(),
					target.getPosition());
			Controller.getInstance().updateGraphicalPiece(null, message);
			this.combat(target);

			return true;
		}
		return false;
	}
}
