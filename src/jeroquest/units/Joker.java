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
import jeroquest.logic.Controller;
import jeroquest.utils.DynamicVectorCharacters;

/**
 * Class that represents a Mummy monster character in the game
 *
 * @author Programming Methodology Professors
 */
public class Joker extends Monster {

	// initial values for the attributes
	protected static final int MOVEMENT = 6;
	protected static final int ATTACK = 2;
	protected static final int DEFENCE = 1;
	protected static final int BODY = 3;
	
	private DynamicVectorCharacters victims;
	/**
	 * Create a mummy from its name
	 * 
	 * @param name name of the mummy
	 */
	public Joker(String name) {
		super(name, MOVEMENT, ATTACK, DEFENCE, BODY);
		victims = new DynamicVectorCharacters();
	}

	
	
	public  DynamicVectorCharacters getVictims() {
		return victims;
	}
	
	public void setVictims(DynamicVectorCharacters victims) {
		this.victims = victims;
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
		return 'J';
	}

	/************************************************
	 * Interface GraphicElement implementation
	 **********************************************/

	// Icon of a mummy
	private static Icon icon = new ImageIcon(ClassLoader.getSystemResource("jeroquest/gui/images/joker.jpg"));

	@Override
	public Icon getImage() {
		return icon;
	}
	
	@Override
	public boolean isEnemy(Character c) {
		return super.isEnemy(c) || (c instanceof Serious);
	}
	
	
	@Override
	public boolean actionCombat() {
		// Attack a random enemy
		DynamicVectorCharacters targets = validTargets();

		if (targets.length() > 0) {
			Character target = null;
			
			//buscamos barbaros
			for( int x = 0; x < targets.length() && target == null; x++)
				if (targets.get(x) instanceof Serious)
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
