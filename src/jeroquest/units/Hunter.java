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
 * Class that represents a Barbarian hero character in the game
 *
 * @author Programming Methodology Professors
 */
public class Hunter extends Character {
	// initial values for the attributes
	protected static final int MOVEMENT = 10;
	protected static final int ATTACK = 4;
	protected static final int DEFENCE = 4;
	protected static final int BODY = 6;
	private DynamicVectorCharacters listaObjetivos;
	private final int tarifa = 100;
	private int beneficio = 0;

	/**
	 * Create a barbarian from its name and the player name
	 * 
	 * @param name   barbarian's name
	 * @param player name of the player that controls it
	 */
	public Hunter(String name, String player) {
		super(name, MOVEMENT, ATTACK, DEFENCE, BODY);
		listaObjetivos = new DynamicVectorCharacters();
		
		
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
		return 'H';
	}

	/************************************************
	 * Interface GraphicElement implementation
	 **********************************************/

	// Barbarian icon
	private static Icon icon = new ImageIcon(ClassLoader.getSystemResource("jeroquest/gui/images/hunter.png"));

	@Override
	public Icon getImage() {
		return icon;
	}
	
	@Override
	public boolean isEnemy(Character c) {
		return (this.listaObjetivos.member(c) || c instanceof Recompensable);
	}

	

	@Override
	public int defend(int impacts) {
		int wounds = 0;

		// it tries to block the impacts with the defence
		for (int totalDefenceDices = getDefence(); (impacts > 0) && (totalDefenceDices > 0); totalDefenceDices--)
			if (Dice.roll() > 4) // a 5 or 6 necessary to block an impact
				impacts--;

		// if any unblocked impact, decrement body points
		if (impacts > 0) {
			// the life of a character cannot be lower then zero
			wounds = Math.min(getBody(), impacts);
			setBody(getBody() - wounds);
			
		}

		return wounds;
	}

	public DynamicVectorCharacters getListaObjetivos() {
		return listaObjetivos;
	}

	public void setListaObjetivos(DynamicVectorCharacters listaObjetivos) {
		this.listaObjetivos = listaObjetivos;
	}
	
	public void initListaObjetivos() {
		listaObjetivos = new DynamicVectorCharacters();
		
		Character [] personajes = Controller.getInstance().getCurrentGame().getCharacters();
		
		
		for(Character c : personajes) {
			if (c != this && c.isAlive() && Dice.roll(4) == 1 )
				listaObjetivos.add(c);
				
		}
	}
	
	
	private int computeReward(Character c) {
		int reward = 0;
		
		if (c instanceof Recompensable) {
			reward += ((Recompensable) c).getRecompensable();
		}
		if (this.listaObjetivos.member(c)) {
			reward = reward + tarifa;
		}
		
		return reward;
	}

}
