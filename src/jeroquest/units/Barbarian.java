/*
 * Programming Methodology Practice. Jeroquest - An example of Object Oriented
 * 
 * @author Programming Methodology Professors
 *
 */
package jeroquest.units;

import javax.swing.Icon;
import javax.swing.ImageIcon;

/**
 * Class that represents a Barbarian hero character in the game
 *
 * @author Programming Methodology Professors
 */
public class Barbarian extends Hero implements Serious {
	// initial values for the attributes
	protected static final int MOVEMENT = 7;
	protected static final int ATTACK = 1;
	protected static final int DEFENCE = 2;
	protected static final int BODY = 8;
	private int seriousness;

	/**
	 * Create a barbarian from its name and the player name
	 * 
	 * @param name   barbarian's name
	 * @param player name of the player that controls it
	 */
	public Barbarian(String name, String player) {
		super(name, MOVEMENT, ATTACK, DEFENCE, BODY, player, new Weapon("Broadsword", 3));
		setSeriousness(0);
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
		return 'B';
	}

	/************************************************
	 * Interface GraphicElement implementation
	 **********************************************/

	// Barbarian icon
	private static Icon icon = new ImageIcon(ClassLoader.getSystemResource("jeroquest/gui/images/barbarian.gif"));

	@Override
	public Icon getImage() {
		return icon;
	}

	@Override
	public int getSeriousness() {
		// TODO Auto-generated method stub
		return seriousness;
	}

	@Override
	public void setSeriousness(int seriousness) {
		this.seriousness = seriousness;
		
	}
	
	@Override
	public void resolveTurn() {
		super.resolveTurn();
		if ( getWeapon() != null && getBody() == getMaxBody())
		setSeriousness(getSeriousness() + 1);
		}

}
