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
 * Class that represents a Mummy monster character in the game
 *
 * @author Programming Methodology Professors
 */
public class DirtyRat extends Monster {

	// initial values for the attributes
	protected static final int MOVEMENT = 4;
	protected static final int ATTACK = 2;
	protected static final int DEFENCE = 2;
	protected static final int BODY = 5;
	
	private boolean fearful;

	/**
	 * Create a mummy from its name
	 * 
	 * @param name name of the mummy
	 */
	public DirtyRat(String name) {
		super(name, MOVEMENT, ATTACK, DEFENCE, BODY);
		setFearful(false);
	}
	
	public boolean isFearful() {
		return fearful;
	}

	public void setFearful(boolean fearful) {
		this.fearful = fearful;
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
		return 'R';
	}

	/************************************************
	 * Interface GraphicElement implementation
	 **********************************************/

	// Icon of a mummy
	private static Icon icon = new ImageIcon(ClassLoader.getSystemResource("jeroquest/gui/images/rat.png"));
	private static Icon icon_fear = new ImageIcon(ClassLoader.getSystemResource("jeroquest/gui/images/fear_rat.png"));
	@Override
	public Icon getImage() {
		if (isFearful())
			
			return icon_fear;	
		
		else
			
			return icon;
	}
	
	
	
	//que ataque a todo incluso otras ratas, tienen q ser cualquier cosa con menos vida q ella
	@Override
	public boolean isEnemy(Character c) {
		return super.isEnemy(c) || (c.getBody() < this.getBody());
	}
	
	 
	
	@Override
	public int defend(int impacts) {
		int wounds = super.defend(impacts);
		if (wounds > 0) {
			if (this.fearful && wounds >= (this.getMaxBody() / 2)) {
				this.setBody(0); // it dies of fear
			} else
				this.fearful = true; // it gets scared of the impact
		} else // the attack didn't damage it
			this.fearful = false;
		return wounds;
	}
	
	@Override
	public void resolveTurn() {
		if (isFearful())
			return;
		super.resolveTurn();
	}
	
	
	public void regenerate() {
		if (this.getBody() != this.getMaxBody()) {
			System.out.println(this.getName() + "Se lame las heridas y gana 1 de vida");
			this.setBody(this.getBody() + 1);
		}
	}

}
